# canvas-mbt Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build `mizchi/canvas`, a pure-MoonBit `CanvasRenderingContext2D`-style 2D rasterizer that writes into an RGBA8 framebuffer and exports PNGs, targeting js/native/wasm-gc.

**Architecture:** Single MoonBit package. Immutable path + state records feed a scanline filler (`raster.mbt`) that writes pixels through a source-over blender (`blend.mbt`) into an internal `FixedArray[Byte]`. `mizchi/font` supplies glyph bitmaps; `mizchi/image` wraps the framebuffer into a PNG. See `docs/superpowers/specs/2026-04-11-canvas-mbt-design.md` for the full spec.

**Tech Stack:** MoonBit (`moon` CLI), `mizchi/font` 0.7.x, `mizchi/image` 0.4.x, `just` task runner, GitHub Actions.

**Working directory:** `~/ghq/github.com/mizchi/canvas-mbt/`. The directory currently only contains `docs/superpowers/specs/` and `docs/superpowers/plans/`. Git is NOT yet initialized — Task 30 performs `git init` as the first commit. **Until Task 30, do not run any `git` command.**

---

## File Map

| File | Responsibility |
|------|-----------------|
| `moon.mod.json` | Module metadata, deps (font, image), `preferred-target: js` |
| `justfile` | `check`/`test`/`release-check`/`ci-all` commands (template + wasm-gc) |
| `.gitignore` | Exclude `_build`, `target`, `.mooncakes`, editor noise |
| `.github/workflows/ci.yml` | Matrix CI for js/native/wasm-gc |
| `README.md` | Short project intro (symlink to `README.mbt.md`) |
| `src/moon.pkg` | Package imports (font, image) |
| `src/top.mbt` | Package-level re-exports and doc comment header |
| `src/color.mbt` | `Color` struct + CSS parser + named colors |
| `src/matrix.mbt` | `Matrix2D` 2×3 affine transform |
| `src/path.mbt` | `Path2D`, `PathCmd`, bezier flattening, arc approximation |
| `src/state.mbt` | `DrawState` record + default |
| `src/canvas.mbt` | `Canvas` struct, framebuffer, `to_image_data`, `to_png`, `clear` |
| `src/blend.mbt` | source-over blend with coverage + global_alpha |
| `src/raster.mbt` | Scanline filler (AA off/on), stroke offset, `fill_path`, `stroke_path` |
| `src/image_ops.mbt` | `draw_image` nearest + bilinear sampler |
| `src/text.mbt` | `fill_text`, `measure_text` on top of `@font.rasterize_glyph` |
| `src/context.mbt` | `Context` (state stack, path buffer) + public methods |
| `src/color_wbtest.mbt` | Color unit tests |
| `src/matrix_wbtest.mbt` | Matrix unit tests |
| `src/path_wbtest.mbt` | Path flatten & arc tests |
| `src/blend_wbtest.mbt` | Blend unit tests |
| `src/raster_wbtest.mbt` | Rasterizer unit tests |
| `src/canvas_test.mbt` | Public blackbox tests for `Canvas`/`Context` |
| `src/text_test.mbt` | Text rendering blackbox test (needs a TTF fixture) |
| `src/image_ops_test.mbt` | draw_image blackbox tests |
| `src/README.mbt.md` | Doc-test / Getting Started |

All tests live alongside sources in `src/` following MoonBit convention.

---

## MoonBit Reminders (read before implementing)

These are known syntax pitfalls in current MoonBit. Respect them in every task:

- `inspect(x, content="...")` — NOT `inspect!`.
- `fail(msg)` — NOT `fail!`.
- Error-returning fn: `-> T raise Error` — NOT `-> T!Error`.
- Type params: `fn[T] foo(x : T) -> T`.
- Method defs: `pub fn Type::method(self : Type, ...) -> ...`.
- `!expr` is the preferred boolean negation (`not(expr)` triggers a deprecation warning under `--deny-warn`; `.not()` on `Bool` is unavailable).
- `@strconv.parse_double` is deprecated → use `@string.parse_double` from `moonbitlang/core/string` (and import that package). The new form takes a `StringView` so pass a substring via `src[begin:end]` instead of rebuilding a `String`.
- To convert a raised error across error types, use: `try expr catch { _ => raise NewError(...) } noraise { v => use(v) }`. `try?` is deprecated.
- `String::has_prefix(prefix)` is the correct prefix check (verified in Task 4).
- `mut` on a struct field is ONLY needed when the field binding is reassigned (`self.field = ...`). Mutating a reference inside the field (e.g., `self.commands.push(...)` on an `Array`) does NOT require `mut` on the field. Under `--deny-warn`, a stale `mut` triggers `unused_mut`. Strip `mut` from any field whose binding isn't reassigned.
- `@math.PI` (uppercase) is the current π constant. `@math.pi` (lowercase) is deprecated and fails `--deny-warn`.
- `unused_mut` / `unused_constructor` warnings fire for fields and enum variants that aren't yet reassigned / constructed. If they appear in a scaffolding-only task (e.g. Task 10's `DrawState`), either (a) strip the `mut` and note that a later task must restore it, or (b) add `::all() -> Array[T]` helper functions to enum types that materialize every variant once. Both are acceptable — prefer whichever produces less churn downstream.
- Labeled-optional-with-default argument syntax: the formatter canonicalizes `name~ : T = default` to `name? : T = default`. Both compile, but expect `?` in stored source.
- `x is None` — `.is_empty()` on `Option` is deprecated.
- `Map::length()` — `.size()` is deprecated.
- `for`-loop state variables CANNOT have type annotations; coerce via literals.
- `///|` separates top-level blocks.
- `String::view(start_offset=, end_offset=).to_string()` — substring via view.
- `String::find(needle)` returns `Int?` — no `index_of`.
- `String::get_char(i) -> Char?` is the idiomatic indexed character accessor (NOT `char_at` — that returns `UInt16` and cannot be passed to `Char`-accepting functions). Wrap in a small helper `fn char_at_or_raise(src, i) -> Char raise ... { match src.get_char(i) { Some(c) => c; None => raise ... } }` if you need raising behavior.
- `reinterpret_as_uint()` — `to_uint()` is deprecated.
- Unused values must be `|> ignore`'d.
- `Bytes` is immutable — mutate in `FixedArray[Byte]`, convert at boundaries. Use `Bytes::makei(len, fn(i) { arr[i] })` for FixedArray → Bytes (no `Bytes::from_fixedarray`).
- Test-scoped imports: `import { "moonbitlang/x/fs" @fs } for "test"` restricts the dep to test builds only. Useful for reading fixture files via `@fs.read_file_to_bytes("fixtures/name.ttf")` — the test process CWD is the project root.
- `inspect` snapshot updates happen via `moon test --update --target js`.
- `moon check --deny-warn --target <t>` is the strict check.
- **`derive(Show)` is deprecated** (warning `[0027]`, fails `--deny-warn`). Everywhere the plan shows `derive(Eq, Show)`, use `derive(Eq)` and add a manual `pub impl Show for T with output(self, logger) { logger.write_string("...") ; logger.write_object(self.field) ; ... }`. `inspect` needs Show at runtime, so `derive(Debug)` alone is insufficient. The Color impl added in Task 2 is the reference pattern.
- **`pub suberror T String` single-constructor shorthand is deprecated** (warning `[0027]`). Use the brace form: `pub suberror ColorParseError { ColorParseError(String) }`. Pattern-match / construct identically: `let ColorParseError(msg) = self`, `raise ColorParseError("...")`.
- **`for ... { ... } else { ... }` is deprecated** (warning `[0027]`). Replace the trailing `else` block with `nobreak`: `for ... { ... break x } nobreak { ... }`.

---

## Task 1: Scaffold the MoonBit module

**Files:**
- Create: `moon.mod.json`
- Create: `.gitignore`
- Create: `justfile`
- Create: `src/moon.pkg`
- Create: `src/top.mbt`

- [ ] **Step 1: Create `moon.mod.json`**

```json
{
  "name": "mizchi/canvas",
  "version": "0.1.0",
  "deps": {
    "mizchi/font": "0.7.0",
    "mizchi/image": "0.3.0"
  },
  "readme": "src/README.mbt.md",
  "repository": "https://github.com/mizchi/canvas-mbt",
  "license": "Apache-2.0",
  "keywords": [
    "moonbit",
    "canvas",
    "2d",
    "rasterizer",
    "png"
  ],
  "description": "Pure-MoonBit headless 2D canvas rasterizer with PNG output.",
  "source": "src",
  "preferred-target": "js"
}
```

- [ ] **Step 2: Create `.gitignore`**

```
_build
target
.mooncakes
node_modules
*.wasm.map
.DS_Store
```

- [ ] **Step 3: Create `justfile`**

```makefile
# canvas-mbt task runner

target := "js"

default: check test

fmt:
    moon fmt

fmt-check:
    moon fmt --check

check:
    moon check --deny-warn --target {{target}}

test:
    moon test --target {{target}}

test-update:
    moon test --update --target {{target}}

info:
    moon info

info-check:
    moon info
    git diff --exit-code -- ':(glob)**/*.generated.mbti'

clean:
    moon clean

release-check: fmt info check test

release-check-all:
    just release-check
    just target=native check test
    just target=wasm-gc check test

ci: fmt-check info-check check test

ci-all:
    just ci
    just target=native check test
    just target=wasm-gc check test
```

- [ ] **Step 4: Create `src/moon.pkg`**

```
import {
  "mizchi/font" @font,
  "mizchi/image" @image,
}
```

- [ ] **Step 5: Create `src/top.mbt` (stub)**

```moonbit
///|
/// canvas-mbt — pure-MoonBit headless 2D canvas rasterizer.
///
/// Entry types: `Canvas`, `Context`, `Path2D`, `Color`, `Matrix2D`.
/// See the individual files for each type's public API.
```

- [ ] **Step 6: `moon update` to fetch deps**

Run: `cd ~/ghq/github.com/mizchi/canvas-mbt && moon update`
Expected: deps for `mizchi/font` and `mizchi/image` resolve into `.mooncakes/`. No errors.

- [ ] **Step 7: `moon check` verifies an empty compile**

Run: `cd ~/ghq/github.com/mizchi/canvas-mbt && moon check --deny-warn --target js`
Expected: exit 0, no warnings.

- [ ] **Step 8: Checkpoint — do NOT commit yet**

Task 30 will initialize git and make the first commit. Move on.

---

## Task 2: Color struct & constructors

**Files:**
- Create: `src/color.mbt`
- Create: `src/color_wbtest.mbt`

- [ ] **Step 1: Write failing test for constructors**

`src/color_wbtest.mbt`:
```moonbit
///|
test "Color rgb constructs 0..255" {
  let c = Color::rgb(10, 20, 30)
  inspect(c.r, content="10")
  inspect(c.g, content="20")
  inspect(c.b, content="30")
  inspect(c.a, content="1")
}

///|
test "Color rgba clamps alpha" {
  let c = Color::rgba(0, 0, 0, 0.5)
  inspect(c.a, content="0.5")
}

///|
test "Color black / white / transparent" {
  inspect(Color::black(), content="Color { r: 0, g: 0, b: 0, a: 1 }")
  inspect(Color::white(), content="Color { r: 255, g: 255, b: 255, a: 1 }")
  inspect(Color::transparent(), content="Color { r: 0, g: 0, b: 0, a: 0 }")
}
```

- [ ] **Step 2: Run test to confirm it fails**

Run: `moon test --target js --package canvas`
Expected: compile error (`Color` undefined).

- [ ] **Step 3: Write minimal `color.mbt`**

```moonbit
///|
/// RGBA color in non-premultiplied form.
/// r/g/b are integers in 0..=255, a is a Double in 0.0..=1.0.
pub struct Color {
  r : Int
  g : Int
  b : Int
  a : Double
} derive(Eq, Show)

///|
pub fn Color::rgb(r : Int, g : Int, b : Int) -> Color {
  { r, g, b, a: 1.0 }
}

///|
pub fn Color::rgba(r : Int, g : Int, b : Int, a : Double) -> Color {
  { r, g, b, a }
}

///|
pub fn Color::black() -> Color {
  { r: 0, g: 0, b: 0, a: 1.0 }
}

///|
pub fn Color::white() -> Color {
  { r: 255, g: 255, b: 255, a: 1.0 }
}

///|
pub fn Color::transparent() -> Color {
  { r: 0, g: 0, b: 0, a: 0.0 }
}
```

- [ ] **Step 4: Run tests and pass**

Run: `moon test --target js`
Expected: all 3 tests pass. If the `Show` output format differs, re-run with `moon test --update --target js` and re-inspect manually.

- [ ] **Step 5: `moon info && moon fmt`**

Run: `moon info && moon fmt`
Expected: `src/pkg.generated.mbti` gets updated, no format changes.

- [ ] **Step 6: Commit checkpoint**

Plan-level only — no git commit yet. Move on.

---

## Task 3: Color::parse — hex forms

**Files:**
- Modify: `src/color.mbt`
- Modify: `src/color_wbtest.mbt`

- [ ] **Step 1: Add failing tests**

Append to `src/color_wbtest.mbt`:
```moonbit
///|
test "Color parse #rgb" {
  inspect(Color::parse("#abc"), content="Color { r: 170, g: 187, b: 204, a: 1 }")
}

///|
test "Color parse #rrggbb" {
  inspect(Color::parse("#ff0080"), content="Color { r: 255, g: 0, b: 128, a: 1 }")
}

///|
test "Color parse #rrggbbaa" {
  inspect(Color::parse("#11223344"), content="Color { r: 17, g: 34, b: 51, a: 0.26666666666666666 }")
}

///|
test "Color parse #rgba short" {
  inspect(Color::parse("#f00a"), content="Color { r: 255, g: 0, b: 0, a: 0.6666666666666666 }")
}
```

- [ ] **Step 2: Run tests — should fail**

Run: `moon test --target js`
Expected: compile error — `parse` undefined.

- [ ] **Step 3: Add error type + hex parser to `src/color.mbt`**

Append to `src/color.mbt`:
```moonbit
///|
pub suberror ColorParseError String derive(Show)

///|
fn hex_nibble(ch : Char) -> Int raise ColorParseError {
  let code = ch.to_int()
  if code >= 0x30 && code <= 0x39 {
    code - 0x30
  } else if code >= 0x41 && code <= 0x46 {
    code - 0x41 + 10
  } else if code >= 0x61 && code <= 0x66 {
    code - 0x61 + 10
  } else {
    raise ColorParseError("invalid hex digit: " + ch.to_string())
  }
}

///|
fn parse_hex(src : String) -> Color raise ColorParseError {
  // src begins with '#'. Supported lengths: 4 (#rgb), 5 (#rgba), 7 (#rrggbb), 9 (#rrggbbaa).
  let len = src.length()
  let chars : Array[Char] = []
  for c in src {
    chars.push(c)
  }
  match len {
    4 => {
      let r = hex_nibble(chars[1]) * 17
      let g = hex_nibble(chars[2]) * 17
      let b = hex_nibble(chars[3]) * 17
      { r, g, b, a: 1.0 }
    }
    5 => {
      let r = hex_nibble(chars[1]) * 17
      let g = hex_nibble(chars[2]) * 17
      let b = hex_nibble(chars[3]) * 17
      let a_i = hex_nibble(chars[4]) * 17
      { r, g, b, a: a_i.to_double() / 255.0 }
    }
    7 => {
      let r = hex_nibble(chars[1]) * 16 + hex_nibble(chars[2])
      let g = hex_nibble(chars[3]) * 16 + hex_nibble(chars[4])
      let b = hex_nibble(chars[5]) * 16 + hex_nibble(chars[6])
      { r, g, b, a: 1.0 }
    }
    9 => {
      let r = hex_nibble(chars[1]) * 16 + hex_nibble(chars[2])
      let g = hex_nibble(chars[3]) * 16 + hex_nibble(chars[4])
      let b = hex_nibble(chars[5]) * 16 + hex_nibble(chars[6])
      let a_i = hex_nibble(chars[7]) * 16 + hex_nibble(chars[8])
      { r, g, b, a: a_i.to_double() / 255.0 }
    }
    _ => raise ColorParseError("unsupported hex length: " + src)
  }
}

///|
pub fn Color::parse(css : String) -> Color raise ColorParseError {
  if css.length() == 0 {
    raise ColorParseError("empty color string")
  }
  let first_char = for c in css {
    break c
  } else {
    raise ColorParseError("empty color string")
  }
  if first_char == '#' {
    parse_hex(css)
  } else {
    raise ColorParseError("unsupported color: " + css)
  }
}
```

- [ ] **Step 4: Run tests**

Run: `moon test --target js`
Expected: 4 new tests pass. If `a` snapshot mismatches due to rounding, update with `moon test --update --target js` and inspect the updated values manually to confirm they match the comments (17 * 17/255 ≈ 0.2666…).

- [ ] **Step 5: `moon fmt`**

Run: `moon fmt`

---

## Task 4: Color::parse — rgb / rgba literals

**Files:**
- Modify: `src/color.mbt`
- Modify: `src/color_wbtest.mbt`

- [ ] **Step 1: Add failing tests**

```moonbit
///|
test "Color parse rgb" {
  inspect(Color::parse("rgb(10,20,30)"), content="Color { r: 10, g: 20, b: 30, a: 1 }")
}

///|
test "Color parse rgba with spaces" {
  inspect(
    Color::parse("rgba( 1 , 2 , 3 , 0.25 )"),
    content="Color { r: 1, g: 2, b: 3, a: 0.25 }",
  )
}
```

- [ ] **Step 2: Run — should fail**

Run: `moon test --target js`
Expected: `unsupported color: rgb(...)` raised.

- [ ] **Step 3: Implement**

Add in `src/color.mbt`:
```moonbit
///|
fn skip_ws(src : Array[Char], i : Int) -> Int {
  let mut j = i
  while j < src.length() &&
        (src[j] == ' ' || src[j] == '\t' || src[j] == '\n' || src[j] == '\r') {
    j = j + 1
  }
  j
}

///|
fn parse_double_token(src : Array[Char], start : Int) -> (Double, Int) raise ColorParseError {
  let mut i = skip_ws(src, start)
  let begin = i
  while i < src.length() {
    let c = src[i]
    let is_digit = c >= '0' && c <= '9'
    if is_digit || c == '.' || c == '-' || c == '+' {
      i = i + 1
    } else {
      break
    }
  }
  if begin == i {
    raise ColorParseError("expected number")
  }
  let mut token = ""
  for k in begin..<i {
    token = token + src[k].to_string()
  }
  match @strconv.parse_double?(token) {
    Ok(v) => (v, skip_ws(src, i))
    Err(_) => raise ColorParseError("invalid number: " + token)
  }
}

///|
fn expect_char(src : Array[Char], i : Int, ch : Char) -> Int raise ColorParseError {
  let j = skip_ws(src, i)
  if j >= src.length() || src[j] != ch {
    raise ColorParseError("expected '" + ch.to_string() + "'")
  }
  skip_ws(src, j + 1)
}

///|
fn parse_rgb_like(src : String, with_alpha : Bool) -> Color raise ColorParseError {
  let chars : Array[Char] = []
  for c in src {
    chars.push(c)
  }
  // Find '(' and ')'.
  let mut i = 0
  while i < chars.length() && chars[i] != '(' {
    i = i + 1
  }
  if i >= chars.length() {
    raise ColorParseError("missing '(' in color: " + src)
  }
  i = i + 1
  let (r, i1) = parse_double_token(chars, i)
  let i2 = expect_char(chars, i1, ',')
  let (g, i3) = parse_double_token(chars, i2)
  let i4 = expect_char(chars, i3, ',')
  let (b, i5) = parse_double_token(chars, i4)
  let a = if with_alpha {
    let i6 = expect_char(chars, i5, ',')
    let (av, _) = parse_double_token(chars, i6)
    av
  } else {
    1.0
  }
  { r: r.to_int(), g: g.to_int(), b: b.to_int(), a }
}
```

Then extend `Color::parse`:
```moonbit
///|
pub fn Color::parse(css : String) -> Color raise ColorParseError {
  if css.length() == 0 {
    raise ColorParseError("empty color string")
  }
  let first_char = for c in css {
    break c
  } else {
    raise ColorParseError("empty color string")
  }
  if first_char == '#' {
    parse_hex(css)
  } else if css.has_prefix("rgba(") {
    parse_rgb_like(css, true)
  } else if css.has_prefix("rgb(") {
    parse_rgb_like(css, false)
  } else {
    raise ColorParseError("unsupported color: " + css)
  }
}
```

Also add `"moonbitlang/core/strconv"` to `src/moon.pkg`:
```
import {
  "mizchi/font" @font,
  "mizchi/image" @image,
  "moonbitlang/core/strconv" @strconv,
}
```

- [ ] **Step 4: Run tests and fix up the parser**

Run: `moon test --target js`
Expected: both new tests pass. If `has_prefix` name differs (`starts_with`), adjust accordingly. If `String` iteration syntax warns, replace with a manual index loop.

- [ ] **Step 5: `moon fmt`**

---

## Task 5: Color::parse — named colors

**Files:**
- Modify: `src/color.mbt`
- Modify: `src/color_wbtest.mbt`

- [ ] **Step 1: Failing tests**

```moonbit
///|
test "Color parse named black" {
  inspect(Color::parse("black"), content="Color { r: 0, g: 0, b: 0, a: 1 }")
}

///|
test "Color parse named transparent" {
  inspect(Color::parse("transparent"), content="Color { r: 0, g: 0, b: 0, a: 0 }")
}

///|
test "Color parse named red" {
  inspect(Color::parse("red"), content="Color { r: 255, g: 0, b: 0, a: 1 }")
}
```

- [ ] **Step 2: Run — should fail**

- [ ] **Step 3: Implement a lookup table**

Add to `src/color.mbt`:
```moonbit
///|
fn named_color(name : String) -> Color? {
  match name {
    "black" => Some({ r: 0, g: 0, b: 0, a: 1.0 })
    "white" => Some({ r: 255, g: 255, b: 255, a: 1.0 })
    "red" => Some({ r: 255, g: 0, b: 0, a: 1.0 })
    "green" => Some({ r: 0, g: 128, b: 0, a: 1.0 })
    "blue" => Some({ r: 0, g: 0, b: 255, a: 1.0 })
    "yellow" => Some({ r: 255, g: 255, b: 0, a: 1.0 })
    "cyan" => Some({ r: 0, g: 255, b: 255, a: 1.0 })
    "magenta" => Some({ r: 255, g: 0, b: 255, a: 1.0 })
    "gray" => Some({ r: 128, g: 128, b: 128, a: 1.0 })
    "silver" => Some({ r: 192, g: 192, b: 192, a: 1.0 })
    "maroon" => Some({ r: 128, g: 0, b: 0, a: 1.0 })
    "olive" => Some({ r: 128, g: 128, b: 0, a: 1.0 })
    "lime" => Some({ r: 0, g: 255, b: 0, a: 1.0 })
    "teal" => Some({ r: 0, g: 128, b: 128, a: 1.0 })
    "navy" => Some({ r: 0, g: 0, b: 128, a: 1.0 })
    "purple" => Some({ r: 128, g: 0, b: 128, a: 1.0 })
    "transparent" => Some({ r: 0, g: 0, b: 0, a: 0.0 })
    _ => None
  }
}
```

Extend `Color::parse`'s final branch:
```moonbit
  } else {
    match named_color(css) {
      Some(c) => c
      None => raise ColorParseError("unsupported color: " + css)
    }
  }
```

- [ ] **Step 4: Run tests**

Run: `moon test --target js`
Expected: all named-color tests pass.

- [ ] **Step 5: `moon fmt && moon info`**

---

## Task 6: Matrix2D basics

**Files:**
- Create: `src/matrix.mbt`
- Create: `src/matrix_wbtest.mbt`

- [ ] **Step 1: Failing tests**

`src/matrix_wbtest.mbt`:
```moonbit
///|
test "identity transforms point unchanged" {
  let m = Matrix2D::identity()
  inspect(m.transform_point(3.0, 4.0), content="(3, 4)")
}

///|
test "translate transforms origin" {
  let m = Matrix2D::identity().translate(5.0, 7.0)
  inspect(m.transform_point(0.0, 0.0), content="(5, 7)")
}

///|
test "scale then translate" {
  let m = Matrix2D::identity().scale(2.0, 3.0).translate(1.0, 1.0)
  // scale then translate == translate is applied before scale in matrix space:
  // result = (1*2, 1*3) + scaled translate? Actually Canvas2D applies
  // transformations in order: scale.then(translate) means input goes through
  // translate first then scale. Confirm via inspect.
  inspect(m.transform_point(0.0, 0.0), content="(2, 3)")
}

///|
test "rotate 90 degrees" {
  let m = Matrix2D::identity().rotate(1.5707963267948966)
  let (x, y) = m.transform_point(1.0, 0.0)
  // Expect approximately (0, 1). Allow rounded snapshot.
  inspect((x * 1e6).round() / 1e6, content="0")
  inspect((y * 1e6).round() / 1e6, content="1")
}
```

- [ ] **Step 2: Run — should fail**

- [ ] **Step 3: Implement `matrix.mbt`**

```moonbit
///|
/// 2×3 affine transform matrix.
/// Column-major: maps (x, y) -> (a*x + c*y + e, b*x + d*y + f).
pub struct Matrix2D {
  a : Double
  b : Double
  c : Double
  d : Double
  e : Double
  f : Double
} derive(Eq, Show)

///|
pub fn Matrix2D::identity() -> Matrix2D {
  { a: 1.0, b: 0.0, c: 0.0, d: 1.0, e: 0.0, f: 0.0 }
}

///|
pub fn Matrix2D::of(
  a : Double, b : Double, c : Double,
  d : Double, e : Double, f : Double,
) -> Matrix2D {
  { a, b, c, d, e, f }
}

///|
pub fn Matrix2D::multiply(self : Matrix2D, o : Matrix2D) -> Matrix2D {
  {
    a: self.a * o.a + self.c * o.b,
    b: self.b * o.a + self.d * o.b,
    c: self.a * o.c + self.c * o.d,
    d: self.b * o.c + self.d * o.d,
    e: self.a * o.e + self.c * o.f + self.e,
    f: self.b * o.e + self.d * o.f + self.f,
  }
}

///|
pub fn Matrix2D::translate(self : Matrix2D, x : Double, y : Double) -> Matrix2D {
  self.multiply(Matrix2D::of(1.0, 0.0, 0.0, 1.0, x, y))
}

///|
pub fn Matrix2D::scale(self : Matrix2D, sx : Double, sy : Double) -> Matrix2D {
  self.multiply(Matrix2D::of(sx, 0.0, 0.0, sy, 0.0, 0.0))
}

///|
pub fn Matrix2D::rotate(self : Matrix2D, angle : Double) -> Matrix2D {
  let c = @math.cos(angle)
  let s = @math.sin(angle)
  self.multiply(Matrix2D::of(c, s, -s, c, 0.0, 0.0))
}

///|
pub fn Matrix2D::transform_point(
  self : Matrix2D, x : Double, y : Double,
) -> (Double, Double) {
  (self.a * x + self.c * y + self.e, self.b * x + self.d * y + self.f)
}
```

Add `"moonbitlang/core/math" @math` to `src/moon.pkg`.

- [ ] **Step 4: Run tests**

Run: `moon test --update --target js && moon test --target js`
Expected: snapshot-update inserts exact doubles, then the test run is green. If the `rotate` test fails, compute the expected via hand and update the snapshot.

- [ ] **Step 5: `moon fmt && moon info`**

---

## Task 7: Path2D — linear commands

**Files:**
- Create: `src/path.mbt`
- Create: `src/path_wbtest.mbt`

- [ ] **Step 1: Failing tests**

`src/path_wbtest.mbt`:
```moonbit
///|
test "Path2D rect pushes 5 commands" {
  let p = Path2D::new()
  p.rect(1.0, 2.0, 3.0, 4.0)
  inspect(p.commands.length(), content="5")
  inspect(
    p.commands[0],
    content="MoveTo(1, 2)",
  )
  inspect(
    p.commands[1],
    content="LineTo(4, 2)",
  )
  inspect(
    p.commands[4],
    content="Close",
  )
}

///|
test "Path2D line_to after move_to" {
  let p = Path2D::new()
  p.move_to(0.0, 0.0)
  p.line_to(10.0, 10.0)
  inspect(p.commands.length(), content="2")
}
```

- [ ] **Step 2: Run — fails**

- [ ] **Step 3: Implement linear path ops**

```moonbit
///|
pub enum PathCmd {
  MoveTo(Double, Double)
  LineTo(Double, Double)
  QuadTo(Double, Double, Double, Double)
  CubicTo(Double, Double, Double, Double, Double, Double)
  Close
} derive(Eq, Show)

///|
pub struct Path2D {
  mut commands : Array[PathCmd]
} derive(Show)

///|
pub fn Path2D::new() -> Path2D {
  { commands: [] }
}

///|
pub fn Path2D::move_to(self : Path2D, x : Double, y : Double) -> Unit {
  self.commands.push(PathCmd::MoveTo(x, y))
}

///|
pub fn Path2D::line_to(self : Path2D, x : Double, y : Double) -> Unit {
  self.commands.push(PathCmd::LineTo(x, y))
}

///|
pub fn Path2D::quadratic_curve_to(
  self : Path2D, cpx : Double, cpy : Double, x : Double, y : Double,
) -> Unit {
  self.commands.push(PathCmd::QuadTo(cpx, cpy, x, y))
}

///|
pub fn Path2D::bezier_curve_to(
  self : Path2D,
  cp1x : Double, cp1y : Double,
  cp2x : Double, cp2y : Double,
  x : Double, y : Double,
) -> Unit {
  self.commands.push(PathCmd::CubicTo(cp1x, cp1y, cp2x, cp2y, x, y))
}

///|
pub fn Path2D::rect(
  self : Path2D, x : Double, y : Double, w : Double, h : Double,
) -> Unit {
  self.commands.push(PathCmd::MoveTo(x, y))
  self.commands.push(PathCmd::LineTo(x + w, y))
  self.commands.push(PathCmd::LineTo(x + w, y + h))
  self.commands.push(PathCmd::LineTo(x, y + h))
  self.commands.push(PathCmd::Close)
}

///|
pub fn Path2D::close(self : Path2D) -> Unit {
  self.commands.push(PathCmd::Close)
}
```

- [ ] **Step 4: Run tests and snapshot-update**

Run: `moon test --update --target js && moon test --target js`
Expected: green.

- [ ] **Step 5: `moon fmt && moon info`**

---

## Task 8: Path2D — arc approximation

**Files:**
- Modify: `src/path.mbt`
- Modify: `src/path_wbtest.mbt`

- [ ] **Step 1: Failing test**

Append:
```moonbit
///|
test "arc 0..pi/2 produces cubic segments" {
  let p = Path2D::new()
  p.arc(0.0, 0.0, 10.0, 0.0, 1.5707963267948966, counterclockwise=false)
  // Expect: 1 MoveTo + 1 CubicTo for a 90° arc.
  inspect(p.commands.length(), content="2")
  match p.commands[0] {
    PathCmd::MoveTo(_, _) => ()
    _ => fail("expected MoveTo at index 0")
  }
  match p.commands[1] {
    PathCmd::CubicTo(_, _, _, _, _, _) => ()
    _ => fail("expected CubicTo at index 1")
  }
}
```

- [ ] **Step 2: Run — fails**

- [ ] **Step 3: Implement arc**

Append to `src/path.mbt`:
```moonbit
///|
/// Approximate a circular arc with cubic Beziers of at most 90° per segment.
/// Uses the standard control-point distance k = 4*(sqrt(2) - 1) / 3.
pub fn Path2D::arc(
  self : Path2D,
  cx : Double,
  cy : Double,
  radius : Double,
  start_angle : Double,
  end_angle : Double,
  counterclockwise~ : Bool = false,
) -> Unit {
  let mut a0 = start_angle
  let mut a1 = end_angle
  if counterclockwise {
    // Ensure a1 < a0 for CCW drawing.
    while a1 > a0 {
      a1 = a1 - 6.283185307179586
    }
  } else {
    while a1 < a0 {
      a1 = a1 + 6.283185307179586
    }
  }
  let x0 = cx + radius * @math.cos(a0)
  let y0 = cy + radius * @math.sin(a0)
  self.commands.push(PathCmd::MoveTo(x0, y0))
  let half_pi = 1.5707963267948966
  let step = if counterclockwise { -half_pi } else { half_pi }
  let mut a = a0
  // Emit ≤90° cubic segments until we reach or pass a1.
  while (not(counterclockwise) && a < a1) ||
        (counterclockwise && a > a1) {
    let next = if counterclockwise {
      if a + step < a1 { a1 } else { a + step }
    } else {
      if a + step > a1 { a1 } else { a + step }
    }
    let delta = next - a
    let k = 4.0 / 3.0 * @math.tan(delta / 4.0)
    let cos_a = @math.cos(a)
    let sin_a = @math.sin(a)
    let cos_n = @math.cos(next)
    let sin_n = @math.sin(next)
    let p1x = cx + radius * (cos_a - k * sin_a)
    let p1y = cy + radius * (sin_a + k * cos_a)
    let p2x = cx + radius * (cos_n + k * sin_n)
    let p2y = cy + radius * (sin_n - k * cos_n)
    let p3x = cx + radius * cos_n
    let p3y = cy + radius * sin_n
    self.commands.push(PathCmd::CubicTo(p1x, p1y, p2x, p2y, p3x, p3y))
    a = next
  }
}
```

- [ ] **Step 4: Run tests**

Run: `moon test --target js`
Expected: green.

- [ ] **Step 5: `moon fmt`**

---

## Task 9: Bezier flattening

**Files:**
- Modify: `src/path.mbt`
- Modify: `src/path_wbtest.mbt`

- [ ] **Step 1: Failing tests**

Append:
```moonbit
///|
test "flatten straight line has 2 points" {
  let cmds : Array[PathCmd] = [
    PathCmd::MoveTo(0.0, 0.0),
    PathCmd::LineTo(10.0, 0.0),
  ]
  let polylines = flatten(cmds, Matrix2D::identity(), 0.25)
  inspect(polylines.length(), content="1")
  inspect(polylines[0].length(), content="2")
}

///|
test "flatten cubic has >4 points" {
  let cmds : Array[PathCmd] = [
    PathCmd::MoveTo(0.0, 0.0),
    PathCmd::CubicTo(10.0, 0.0, 10.0, 10.0, 0.0, 10.0),
  ]
  let polylines = flatten(cmds, Matrix2D::identity(), 0.25)
  inspect(polylines.length(), content="1")
  // At flatness 0.25 the default curve should subdivide into many points.
  let points = polylines[0]
  inspect(points.length() >= 5, content="true")
}
```

- [ ] **Step 2: Run — fails**

- [ ] **Step 3: Implement `flatten`**

Append to `src/path.mbt`:
```moonbit
///|
/// Flatten a Path2D command stream into polylines in destination space.
/// Each `Close` or `MoveTo` starts a new sub-polyline.
pub fn flatten(
  cmds : Array[PathCmd],
  matrix : Matrix2D,
  flatness : Double,
) -> Array[Array[(Double, Double)]] {
  let polylines : Array[Array[(Double, Double)]] = []
  let mut current : Array[(Double, Double)] = []
  let mut cx = 0.0
  let mut cy = 0.0
  let mut start_x = 0.0
  let mut start_y = 0.0
  for cmd in cmds {
    match cmd {
      PathCmd::MoveTo(x, y) => {
        if current.length() > 0 {
          polylines.push(current)
        }
        current = []
        let (px, py) = matrix.transform_point(x, y)
        current.push((px, py))
        cx = x
        cy = y
        start_x = x
        start_y = y
      }
      PathCmd::LineTo(x, y) => {
        let (px, py) = matrix.transform_point(x, y)
        current.push((px, py))
        cx = x
        cy = y
      }
      PathCmd::QuadTo(x1, y1, x, y) => {
        flatten_quad(cx, cy, x1, y1, x, y, matrix, flatness, current)
        cx = x
        cy = y
      }
      PathCmd::CubicTo(x1, y1, x2, y2, x, y) => {
        flatten_cubic(cx, cy, x1, y1, x2, y2, x, y, matrix, flatness, current)
        cx = x
        cy = y
      }
      PathCmd::Close => {
        let (px, py) = matrix.transform_point(start_x, start_y)
        current.push((px, py))
        polylines.push(current)
        current = []
        cx = start_x
        cy = start_y
      }
    }
  }
  if current.length() > 0 {
    polylines.push(current)
  }
  polylines
}

///|
fn flatten_quad(
  x0 : Double, y0 : Double,
  x1 : Double, y1 : Double,
  x2 : Double, y2 : Double,
  matrix : Matrix2D,
  flatness : Double,
  out : Array[(Double, Double)],
) -> Unit {
  // Approximation error estimate: distance of control point from the midpoint.
  let (tx0, ty0) = matrix.transform_point(x0, y0)
  let (tx1, ty1) = matrix.transform_point(x1, y1)
  let (tx2, ty2) = matrix.transform_point(x2, y2)
  let mx = (tx0 + tx2) * 0.5
  let my = (ty0 + ty2) * 0.5
  let dx = tx1 - mx
  let dy = ty1 - my
  let err_sq = dx * dx + dy * dy
  if err_sq <= flatness * flatness {
    out.push((tx2, ty2))
    return
  }
  let x01 = (x0 + x1) * 0.5
  let y01 = (y0 + y1) * 0.5
  let x12 = (x1 + x2) * 0.5
  let y12 = (y1 + y2) * 0.5
  let xm = (x01 + x12) * 0.5
  let ym = (y01 + y12) * 0.5
  flatten_quad(x0, y0, x01, y01, xm, ym, matrix, flatness, out)
  flatten_quad(xm, ym, x12, y12, x2, y2, matrix, flatness, out)
}

///|
fn flatten_cubic(
  x0 : Double, y0 : Double,
  x1 : Double, y1 : Double,
  x2 : Double, y2 : Double,
  x3 : Double, y3 : Double,
  matrix : Matrix2D,
  flatness : Double,
  out : Array[(Double, Double)],
) -> Unit {
  let (tx0, ty0) = matrix.transform_point(x0, y0)
  let (tx1, ty1) = matrix.transform_point(x1, y1)
  let (tx2, ty2) = matrix.transform_point(x2, y2)
  let (tx3, ty3) = matrix.transform_point(x3, y3)
  // Use distance of control points from the chord as a flatness estimate.
  let dx = tx3 - tx0
  let dy = ty3 - ty0
  let chord_sq = dx * dx + dy * dy
  let max_err_sq = if chord_sq == 0.0 {
    let ex = tx1 - tx0
    let ey = ty1 - ty0
    let fx = tx2 - tx0
    let fy = ty2 - ty0
    let e = ex * ex + ey * ey
    let f = fx * fx + fy * fy
    if e > f { e } else { f }
  } else {
    let d1 = (tx1 - tx0) * dy - (ty1 - ty0) * dx
    let d2 = (tx2 - tx0) * dy - (ty2 - ty0) * dx
    let d1_sq = d1 * d1 / chord_sq
    let d2_sq = d2 * d2 / chord_sq
    if d1_sq > d2_sq { d1_sq } else { d2_sq }
  }
  if max_err_sq <= flatness * flatness {
    out.push((tx3, ty3))
    return
  }
  // de Casteljau subdivision at t = 0.5
  let x01 = (x0 + x1) * 0.5
  let y01 = (y0 + y1) * 0.5
  let x12 = (x1 + x2) * 0.5
  let y12 = (y1 + y2) * 0.5
  let x23 = (x2 + x3) * 0.5
  let y23 = (y2 + y3) * 0.5
  let x012 = (x01 + x12) * 0.5
  let y012 = (y01 + y12) * 0.5
  let x123 = (x12 + x23) * 0.5
  let y123 = (y12 + y23) * 0.5
  let xm = (x012 + x123) * 0.5
  let ym = (y012 + y123) * 0.5
  flatten_cubic(x0, y0, x01, y01, x012, y012, xm, ym, matrix, flatness, out)
  flatten_cubic(xm, ym, x123, y123, x23, y23, x3, y3, matrix, flatness, out)
}
```

- [ ] **Step 4: Run tests**

Run: `moon test --target js`
Expected: green.

- [ ] **Step 5: `moon fmt`**

---

## Task 10: DrawState record

**Files:**
- Create: `src/state.mbt`

- [ ] **Step 1: No-test file (plain data) — write it**

```moonbit
///|
/// Mutable drawing state maintained by `Context`.
/// Snapshots of this struct are pushed onto the stack by `save`/`restore`.
pub struct DrawState {
  mut fill_style : Color
  mut stroke_style : Color
  mut line_width : Double
  mut global_alpha : Double
  mut transform : Matrix2D
  mut font : @font.TTFont?
  mut font_size : Double
  mut text_align : TextAlign
  mut text_baseline : TextBaseline
}

///|
pub enum TextAlign { Start; End; Left; Right; Center } derive(Eq, Show)

///|
pub enum TextBaseline { Alphabetic; Top; Middle; Bottom } derive(Eq, Show)

///|
pub fn DrawState::default() -> DrawState {
  {
    fill_style: Color::black(),
    stroke_style: Color::black(),
    line_width: 1.0,
    global_alpha: 1.0,
    transform: Matrix2D::identity(),
    font: None,
    font_size: 10.0,
    text_align: TextAlign::Start,
    text_baseline: TextBaseline::Alphabetic,
  }
}

///|
/// Returns a value-copy of the state (for the save-stack).
pub fn DrawState::snapshot(self : DrawState) -> DrawState {
  {
    fill_style: self.fill_style,
    stroke_style: self.stroke_style,
    line_width: self.line_width,
    global_alpha: self.global_alpha,
    transform: self.transform,
    font: self.font,
    font_size: self.font_size,
    text_align: self.text_align,
    text_baseline: self.text_baseline,
  }
}
```

- [ ] **Step 2: `moon check`**

Run: `moon check --deny-warn --target js`
Expected: exit 0.

- [ ] **Step 3: `moon info`**

---

## Task 11: Canvas struct + framebuffer basics

**Files:**
- Create: `src/canvas.mbt`
- Create: `src/canvas_test.mbt`

- [ ] **Step 1: Failing test**

`src/canvas_test.mbt`:
```moonbit
///|
test "Canvas::new allocates framebuffer" {
  let c = @canvas.Canvas::new(4, 4)
  inspect(c.width, content="4")
  inspect(c.height, content="4")
  // 4*4*4 = 64 bytes, all zero.
  let data = c.to_image_data().data
  inspect(data.length(), content="64")
  inspect(data[0], content="b'\\x00'")
}

///|
test "Canvas::clear zeroes the buffer" {
  let c = @canvas.Canvas::new(2, 2)
  c.pixels[0] = b'\xFF'
  c.clear()
  inspect(c.pixels[0], content="b'\\x00'")
}
```

(`@canvas` is the self-import — tests in `src/*_test.mbt` are blackbox tests so they reference the package as `@canvas`.)

- [ ] **Step 2: Run — fails**

- [ ] **Step 3: Implement `canvas.mbt`**

```moonbit
///|
/// Headless 2D canvas backed by an RGBA8 (non-premultiplied) framebuffer.
pub struct Canvas {
  width : Int
  height : Int
  mut pixels : FixedArray[Byte]
  antialias : Bool
}

///|
pub fn Canvas::new(
  width : Int, height : Int, antialias~ : Bool = true,
) -> Canvas {
  let len = width * height * 4
  { width, height, pixels: FixedArray::make(len, b'\x00'), antialias }
}

///|
pub fn Canvas::clear(self : Canvas) -> Unit {
  for i in 0..<self.pixels.length() {
    self.pixels[i] = b'\x00'
  }
}

///|
pub fn Canvas::to_image_data(self : Canvas) -> @image.ImageData {
  let bytes = Bytes::from_fixedarray(self.pixels)
  { width: self.width, height: self.height, data: bytes }
}

///|
pub fn Canvas::to_png(self : Canvas) -> Bytes raise @image.EncodeError {
  @image.encode_png(self.to_image_data())
}
```

- [ ] **Step 4: Run tests**

Run: `moon test --update --target js && moon test --target js`
Expected: green. If `Bytes::from_fixedarray` has a different name, check with `moon doc 'Bytes::from'` and adjust.

- [ ] **Step 5: `moon info && moon fmt`**

---

## Task 12: Canvas::context stub

**Files:**
- Modify: `src/canvas.mbt`
- Create: `src/context.mbt`

- [ ] **Step 1: Write the stub Context type so `Canvas::context` compiles**

`src/context.mbt`:
```moonbit
///|
/// 2D drawing context. Mirrors a subset of `CanvasRenderingContext2D`.
pub struct Context {
  canvas : Canvas
  mut state : DrawState
  stack : Array[DrawState]
  mut current_path : Path2D
}

///|
pub fn Context::new(canvas : Canvas) -> Context {
  {
    canvas,
    state: DrawState::default(),
    stack: [],
    current_path: Path2D::new(),
  }
}
```

- [ ] **Step 2: Add `Canvas::context`**

Append to `src/canvas.mbt`:
```moonbit
///|
pub fn Canvas::context(self : Canvas) -> Context {
  Context::new(self)
}
```

- [ ] **Step 3: `moon check`**

Run: `moon check --deny-warn --target js`
Expected: exit 0.

- [ ] **Step 4: `moon info`**

---

## Task 13: Blend — source-over with coverage

**Files:**
- Create: `src/blend.mbt`
- Create: `src/blend_wbtest.mbt`

- [ ] **Step 1: Failing tests**

`src/blend_wbtest.mbt`:
```moonbit
///|
test "blend red opaque over transparent" {
  let pixels = FixedArray::make(4, b'\x00')
  blend_over(pixels, 0, Color::rgb(255, 0, 0), 256, 1.0)
  inspect(pixels[0], content="b'\\xff'")
  inspect(pixels[1], content="b'\\x00'")
  inspect(pixels[2], content="b'\\x00'")
  inspect(pixels[3], content="b'\\xff'")
}

///|
test "blend zero coverage is noop" {
  let pixels = FixedArray::make(4, b'\x00')
  pixels[0] = b'\x10'
  blend_over(pixels, 0, Color::rgb(255, 0, 0), 0, 1.0)
  inspect(pixels[0], content="b'\\x10'")
}

///|
test "blend half alpha half coverage" {
  let pixels = FixedArray::make(4, b'\x00')
  blend_over(pixels, 0, Color::rgba(200, 100, 50, 0.5), 128, 1.0)
  // src_a = 0.5 * 128/256 = 0.25
  // out = (200, 100, 50, 0.25) over transparent → integer-rounded
  inspect(pixels[3], content="b'@'")
}
```

- [ ] **Step 2: Run — fails**

- [ ] **Step 3: Implement**

```moonbit
///|
/// Source-over blend into a pixel at `offset` in a RGBA8 non-premultiplied buffer.
///
/// `coverage` is an integer 0..=256 (256 == fully covered).
/// `global_alpha` multiplies the source alpha further.
pub fn blend_over(
  pixels : FixedArray[Byte],
  offset : Int,
  src : Color,
  coverage : Int,
  global_alpha : Double,
) -> Unit {
  if coverage == 0 {
    return
  }
  let src_a = src.a * (coverage.to_double() / 256.0) * global_alpha
  if src_a <= 0.0 {
    return
  }
  let dr = pixels[offset].to_int()
  let dg = pixels[offset + 1].to_int()
  let db = pixels[offset + 2].to_int()
  let da = pixels[offset + 3].to_int().to_double() / 255.0
  let sr = src.r.to_double()
  let sg = src.g.to_double()
  let sb = src.b.to_double()
  let one_minus_src_a = 1.0 - src_a
  let out_a = src_a + da * one_minus_src_a
  if out_a <= 0.0 {
    pixels[offset] = b'\x00'
    pixels[offset + 1] = b'\x00'
    pixels[offset + 2] = b'\x00'
    pixels[offset + 3] = b'\x00'
    return
  }
  let out_r = (sr * src_a + dr.to_double() * da * one_minus_src_a) / out_a
  let out_g = (sg * src_a + dg.to_double() * da * one_minus_src_a) / out_a
  let out_b = (sb * src_a + db.to_double() * da * one_minus_src_a) / out_a
  pixels[offset] = clamp_u8(out_r)
  pixels[offset + 1] = clamp_u8(out_g)
  pixels[offset + 2] = clamp_u8(out_b)
  pixels[offset + 3] = clamp_u8(out_a * 255.0)
}

///|
fn clamp_u8(v : Double) -> Byte {
  if v <= 0.0 {
    b'\x00'
  } else if v >= 255.0 {
    b'\xFF'
  } else {
    (v + 0.5).to_int().to_byte()
  }
}
```

- [ ] **Step 4: Run tests**

Run: `moon test --update --target js && moon test --target js`
Expected: green. The third snapshot (`b'@'` == 0x40 == 64) is `round(0.25 * 255) == 64`; confirm after `--update`.

- [ ] **Step 5: `moon fmt && moon info`**

---

## Task 14: Raster — polygon fill (AA off)

**Files:**
- Create: `src/raster.mbt`
- Create: `src/raster_wbtest.mbt`

- [ ] **Step 1: Failing test**

`src/raster_wbtest.mbt`:
```moonbit
///|
test "fill rect 1x1 at (0,0) without AA" {
  let pixels = FixedArray::make(4 * 4 * 4, b'\x00')
  let polylines : Array[Array[(Double, Double)]] = [
    [(0.0, 0.0), (1.0, 0.0), (1.0, 1.0), (0.0, 1.0), (0.0, 0.0)],
  ]
  fill_polylines(pixels, 4, 4, polylines, Color::rgb(255, 0, 0), 1.0, false)
  inspect(pixels[0], content="b'\\xff'")
  inspect(pixels[3], content="b'\\xff'")
  // next pixel must remain clear
  inspect(pixels[4], content="b'\\x00'")
}

///|
test "fill rect 2x2 at (1,1) without AA" {
  let pixels = FixedArray::make(4 * 4 * 4, b'\x00')
  let polylines : Array[Array[(Double, Double)]] = [
    [(1.0, 1.0), (3.0, 1.0), (3.0, 3.0), (1.0, 3.0), (1.0, 1.0)],
  ]
  fill_polylines(pixels, 4, 4, polylines, Color::rgb(0, 255, 0), 1.0, false)
  // (1,1) green
  inspect(pixels[(1 * 4 + 1) * 4 + 1], content="b'\\xff'")
  // (2,2) green
  inspect(pixels[(2 * 4 + 2) * 4 + 1], content="b'\\xff'")
  // (0,0) untouched
  inspect(pixels[0], content="b'\\x00'")
}
```

- [ ] **Step 2: Run — fails**

- [ ] **Step 3: Implement the scanline filler (AA off path)**

```moonbit
///|
/// Active edge record used by the scanline rasterizer.
priv struct Edge {
  y_top : Int
  y_bot : Int
  mut x : Double
  dx : Double
  winding : Int
}

///|
fn build_edges(
  polylines : Array[Array[(Double, Double)]],
) -> Array[Edge] {
  let edges : Array[Edge] = []
  for line in polylines {
    if line.length() < 2 {
      continue
    }
    for i in 0..<(line.length() - 1) {
      let (x0, y0) = line[i]
      let (x1, y1) = line[i + 1]
      if y0 == y1 {
        continue
      }
      let (sy, ey, sx, ex, winding) = if y0 < y1 {
        (y0, y1, x0, x1, 1)
      } else {
        (y1, y0, x1, x0, -1)
      }
      let y_top = sy.ceil().to_int()
      let y_bot = ey.ceil().to_int()
      if y_top >= y_bot {
        continue
      }
      let slope = (ex - sx) / (ey - sy)
      let x_at_top = sx + slope * (y_top.to_double() - sy)
      edges.push({ y_top, y_bot, x: x_at_top, dx: slope, winding })
    }
  }
  edges
}

///|
/// Fills polylines using the non-zero winding rule. `aa` is ignored here
/// (AA path added in Task 15).
pub fn fill_polylines(
  pixels : FixedArray[Byte],
  width : Int,
  height : Int,
  polylines : Array[Array[(Double, Double)]],
  color : Color,
  global_alpha : Double,
  aa : Bool,
) -> Unit {
  if aa {
    fill_polylines_aa(pixels, width, height, polylines, color, global_alpha)
    return
  }
  let edges = build_edges(polylines)
  if edges.length() == 0 {
    return
  }
  // Find vertical bounds.
  let mut y_min = height
  let mut y_max = 0
  for e in edges {
    if e.y_top < y_min {
      y_min = e.y_top
    }
    if e.y_bot > y_max {
      y_max = e.y_bot
    }
  }
  if y_min < 0 {
    y_min = 0
  }
  if y_max > height {
    y_max = height
  }
  for y in y_min..<y_max {
    // Collect active edges and their x intersection at scanline center y+0.5.
    let active : Array[(Double, Int)] = []
    for e in edges {
      if e.y_top <= y && y < e.y_bot {
        active.push((e.x + e.dx * (y.to_double() + 0.5 - e.y_top.to_double()), e.winding))
      }
    }
    active.sort_by(fn(a, b) {
      if a.0 < b.0 {
        -1
      } else if a.0 > b.0 {
        1
      } else {
        0
      }
    })
    // Walk sorted crossings with non-zero winding accumulation.
    let mut winding = 0
    let mut prev_x = 0.0
    for crossing in active {
      let (x, w) = crossing
      if winding != 0 {
        let x0 = prev_x
        let x1 = x
        let ix0 = if x0 < 0.0 { 0 } else { x0.ceil().to_int() }
        let ix1_d = if x1 > width.to_double() { width.to_double() } else { x1 }
        let ix1 = ix1_d.ceil().to_int()
        for x_pix in ix0..<ix1 {
          let offset = (y * width + x_pix) * 4
          blend_over(pixels, offset, color, 256, global_alpha)
        }
      }
      winding = winding + w
      prev_x = x
    }
  }
}

///|
/// Placeholder — filled in by Task 15.
fn fill_polylines_aa(
  _pixels : FixedArray[Byte],
  _width : Int,
  _height : Int,
  _polylines : Array[Array[(Double, Double)]],
  _color : Color,
  _global_alpha : Double,
) -> Unit {
  // Task 15 replaces this.
}
```

- [ ] **Step 4: Run tests**

Run: `moon test --target js`
Expected: both tests green. If `sort_by` is named differently in current stdlib, use `active.sort` with a comparator or manual insertion sort.

- [ ] **Step 5: `moon fmt`**

---

## Task 15: Raster — 4×4 AA supersampling

**Files:**
- Modify: `src/raster.mbt`
- Modify: `src/raster_wbtest.mbt`

- [ ] **Step 1: Failing test**

Append:
```moonbit
///|
test "AA triangle produces partial coverage on edge" {
  let pixels = FixedArray::make(8 * 8 * 4, b'\x00')
  let polylines : Array[Array[(Double, Double)]] = [
    [(0.0, 0.0), (8.0, 0.0), (0.0, 8.0), (0.0, 0.0)],
  ]
  fill_polylines(pixels, 8, 8, polylines, Color::rgb(255, 255, 255), 1.0, true)
  // Count pixels whose alpha is strictly between 0 and 255 — that's the AA
  // border we expect for a diagonal edge.
  let mut partial = 0
  for i in 0..<(8 * 8) {
    let a = pixels[i * 4 + 3]
    if a > b'\x00' && a < b'\xFF' {
      partial = partial + 1
    }
  }
  inspect(partial >= 1, content="true")
}
```

- [ ] **Step 2: Run — should fail (currently noop)**

- [ ] **Step 3: Implement `fill_polylines_aa`**

Replace the stub with:
```moonbit
///|
fn fill_polylines_aa(
  pixels : FixedArray[Byte],
  width : Int,
  height : Int,
  polylines : Array[Array[(Double, Double)]],
  color : Color,
  global_alpha : Double,
) -> Unit {
  let edges = build_edges(polylines)
  if edges.length() == 0 {
    return
  }
  // Vertical bounds with 0.25 padding to catch sub-row AA.
  let mut y_min = height
  let mut y_max = 0
  for e in edges {
    if e.y_top < y_min {
      y_min = e.y_top
    }
    if e.y_bot > y_max {
      y_max = e.y_bot
    }
  }
  if y_min < 0 {
    y_min = 0
  }
  if y_max > height {
    y_max = height
  }
  // Re-use a per-row coverage buffer (0..256 per pixel).
  let coverage = FixedArray::make(width, 0)
  for y in y_min..<y_max {
    // Reset coverage row.
    for i in 0..<width {
      coverage[i] = 0
    }
    // Accumulate coverage from 4 sub-rows and 4 sub-columns.
    for sy in 0..<4 {
      let sample_y = y.to_double() + (sy.to_double() + 0.5) / 4.0
      let active : Array[(Double, Int)] = []
      for e in edges {
        if e.y_top.to_double() <= sample_y && sample_y < e.y_bot.to_double() {
          active.push(
            (e.x + e.dx * (sample_y - e.y_top.to_double()), e.winding),
          )
        }
      }
      active.sort_by(fn(a, b) {
        if a.0 < b.0 {
          -1
        } else if a.0 > b.0 {
          1
        } else {
          0
        }
      })
      let mut winding = 0
      let mut prev_x = 0.0
      for crossing in active {
        let (x, w) = crossing
        if winding != 0 {
          let x0 = if prev_x < 0.0 { 0.0 } else { prev_x }
          let x1 = if x > width.to_double() { width.to_double() } else { x }
          if x0 < x1 {
            // Fractional coverage over [x0, x1] within each integer pixel,
            // using 4 sub-columns (each worth 4 coverage units, total 16 for
            // a fully covered sub-row = 4 scanlines × 4 cols = 16 units per
            // pixel per sub-row; overall up to 256 per pixel across 4 sub-rows).
            let ix0 = x0.floor().to_int()
            let ix1 = x1.ceil().to_int()
            for px in ix0..<ix1 {
              if px < 0 || px >= width {
                continue
              }
              let left = if x0 > px.to_double() { x0 } else { px.to_double() }
              let right = if x1 < px.to_double() + 1.0 {
                x1
              } else {
                px.to_double() + 1.0
              }
              let frac = right - left
              if frac > 0.0 {
                // 1 full sub-row pixel = 16 coverage units.
                let units = (frac * 16.0 + 0.5).to_int()
                coverage[px] = coverage[px] + units
              }
            }
          }
        }
        winding = winding + w
        prev_x = x
      }
    }
    // Flush row.
    for px in 0..<width {
      let c = coverage[px]
      if c > 0 {
        let c_clamped = if c > 256 { 256 } else { c }
        let offset = (y * width + px) * 4
        blend_over(pixels, offset, color, c_clamped, global_alpha)
      }
    }
  }
}
```

- [ ] **Step 4: Run tests**

Run: `moon test --target js`
Expected: the earlier AA-off tests still pass, and the new AA test passes (`partial >= 1`).

- [ ] **Step 5: `moon fmt`**

---

## Task 16: Raster — stroke (polyline offset → fill)

**Files:**
- Modify: `src/raster.mbt`
- Modify: `src/raster_wbtest.mbt`

- [ ] **Step 1: Failing test**

Append:
```moonbit
///|
test "stroke horizontal line writes to the row band" {
  let pixels = FixedArray::make(8 * 8 * 4, b'\x00')
  let polylines : Array[Array[(Double, Double)]] = [
    [(1.0, 4.0), (7.0, 4.0)],
  ]
  stroke_polylines(
    pixels, 8, 8, polylines, Color::rgb(255, 255, 255), 2.0, 1.0, false,
  )
  // y = 3 and y = 4 should have some opaque pixels; y = 0 should not.
  let mut hit_row3 = false
  let mut hit_row4 = false
  for x in 0..<8 {
    if pixels[(3 * 8 + x) * 4 + 3] > b'\x00' {
      hit_row3 = true
    }
    if pixels[(4 * 8 + x) * 4 + 3] > b'\x00' {
      hit_row4 = true
    }
  }
  inspect(hit_row3, content="true")
  inspect(hit_row4, content="true")
}
```

- [ ] **Step 2: Run — fails**

- [ ] **Step 3: Implement**

```moonbit
///|
/// Stroke each polyline by expanding it into an offset polygon and filling.
/// Cap = butt, join = miter with bevel fallback beyond the limit.
pub fn stroke_polylines(
  pixels : FixedArray[Byte],
  width : Int,
  height : Int,
  polylines : Array[Array[(Double, Double)]],
  color : Color,
  line_width : Double,
  global_alpha : Double,
  aa : Bool,
) -> Unit {
  let half_w = line_width * 0.5
  let miter_limit = 10.0
  let outlined : Array[Array[(Double, Double)]] = []
  for line in polylines {
    if line.length() < 2 {
      continue
    }
    let left : Array[(Double, Double)] = []
    let right : Array[(Double, Double)] = []
    for i in 0..<line.length() {
      let (x, y) = line[i]
      let (px, py) = if i == 0 {
        line[1]
      } else {
        line[i - 1]
      }
      let (nx, ny) = if i == line.length() - 1 {
        line[i - 1]
      } else {
        line[i + 1]
      }
      // Direction vectors for segment before and after this vertex.
      let (in_dx, in_dy) = if i == 0 {
        (px - x, py - y)
      } else {
        (x - px, y - py)
      }
      let (out_dx, out_dy) = if i == line.length() - 1 {
        (x - nx, y - ny)
      } else {
        (nx - x, ny - y)
      }
      let in_len = (in_dx * in_dx + in_dy * in_dy).sqrt()
      let out_len = (out_dx * out_dx + out_dy * out_dy).sqrt()
      let in_nx = if in_len == 0.0 { 0.0 } else { -in_dy / in_len }
      let in_ny = if in_len == 0.0 { 0.0 } else { in_dx / in_len }
      let out_nx = if out_len == 0.0 { 0.0 } else { -out_dy / out_len }
      let out_ny = if out_len == 0.0 { 0.0 } else { out_dx / out_len }
      let avg_nx = (in_nx + out_nx) * 0.5
      let avg_ny = (in_ny + out_ny) * 0.5
      let avg_len_sq = avg_nx * avg_nx + avg_ny * avg_ny
      let (off_x, off_y) = if i == 0 || i == line.length() - 1 {
        // Butt endcap — use the segment's own normal, not the average.
        let nxv = if i == 0 { out_nx } else { in_nx }
        let nyv = if i == 0 { out_ny } else { in_ny }
        (nxv * half_w, nyv * half_w)
      } else if avg_len_sq < 1.0e-12 {
        (in_nx * half_w, in_ny * half_w)
      } else {
        // Miter length = half_w / (avg · in_normal)
        let dot = avg_nx * in_nx + avg_ny * in_ny
        if dot < 1.0 / miter_limit {
          // Bevel fallback — fall back to the incoming normal.
          (in_nx * half_w, in_ny * half_w)
        } else {
          let factor = half_w / dot
          (avg_nx * factor, avg_ny * factor)
        }
      }
      left.push((x + off_x, y + off_y))
      right.push((x - off_x, y - off_y))
    }
    // Build closed polygon: left forward, right backward, close.
    let polygon : Array[(Double, Double)] = []
    for p in left {
      polygon.push(p)
    }
    for i in 0..<right.length() {
      polygon.push(right[right.length() - 1 - i])
    }
    polygon.push(left[0])
    outlined.push(polygon)
  }
  fill_polylines(pixels, width, height, outlined, color, global_alpha, aa)
}
```

- [ ] **Step 4: Run tests**

Run: `moon test --target js`
Expected: the stroke test passes (AA off). The earlier tests still pass.

- [ ] **Step 5: `moon fmt`**

---

## Task 17: Context — state stack

**Files:**
- Modify: `src/context.mbt`
- Create: `src/context_wbtest.mbt`

- [ ] **Step 1: Failing test**

`src/context_wbtest.mbt`:
```moonbit
///|
test "save + restore returns to previous state" {
  let canvas = Canvas::new(4, 4)
  let ctx = canvas.context()
  ctx.set_line_width(2.5)
  ctx.save()
  ctx.set_line_width(7.0)
  inspect(ctx.state.line_width, content="7")
  ctx.restore()
  inspect(ctx.state.line_width, content="2.5")
}

///|
test "restore without save is a no-op" {
  let canvas = Canvas::new(2, 2)
  let ctx = canvas.context()
  ctx.restore()
  inspect(ctx.state.line_width, content="1")
}
```

- [ ] **Step 2: Run — fails**

- [ ] **Step 3: Implement the setters and stack**

Append to `src/context.mbt`:
```moonbit
///|
pub fn Context::set_fill_style(self : Context, c : Color) -> Unit {
  self.state.fill_style = c
}

///|
pub fn Context::set_stroke_style(self : Context, c : Color) -> Unit {
  self.state.stroke_style = c
}

///|
pub fn Context::set_line_width(self : Context, w : Double) -> Unit {
  self.state.line_width = w
}

///|
pub fn Context::set_global_alpha(self : Context, a : Double) -> Unit {
  self.state.global_alpha = a
}

///|
pub fn Context::set_font(
  self : Context, font : @font.TTFont, size_px : Double,
) -> Unit {
  self.state.font = Some(font)
  self.state.font_size = size_px
}

///|
pub fn Context::set_text_align(self : Context, align : TextAlign) -> Unit {
  self.state.text_align = align
}

///|
pub fn Context::set_text_baseline(
  self : Context, baseline : TextBaseline,
) -> Unit {
  self.state.text_baseline = baseline
}

///|
pub fn Context::save(self : Context) -> Unit {
  self.stack.push(self.state.snapshot())
}

///|
pub fn Context::restore(self : Context) -> Unit {
  match self.stack.pop() {
    Some(prev) => self.state = prev
    None => ()
  }
}
```

- [ ] **Step 4: Run tests**

Run: `moon test --target js`
Expected: both pass.

- [ ] **Step 5: `moon fmt && moon info`**

---

## Task 18: Context — transforms

**Files:**
- Modify: `src/context.mbt`
- Modify: `src/context_wbtest.mbt`

- [ ] **Step 1: Failing test**

```moonbit
///|
test "translate composes with scale" {
  let canvas = Canvas::new(4, 4)
  let ctx = canvas.context()
  ctx.translate(2.0, 3.0)
  ctx.scale(2.0, 2.0)
  inspect(ctx.state.transform.transform_point(1.0, 1.0), content="(4, 5)")
}

///|
test "reset_transform returns identity" {
  let canvas = Canvas::new(4, 4)
  let ctx = canvas.context()
  ctx.translate(5.0, 6.0)
  ctx.reset_transform()
  inspect(ctx.state.transform, content="Matrix2D { a: 1, b: 0, c: 0, d: 1, e: 0, f: 0 }")
}
```

- [ ] **Step 2: Run — fails**

- [ ] **Step 3: Implement**

```moonbit
///|
pub fn Context::translate(self : Context, x : Double, y : Double) -> Unit {
  self.state.transform = self.state.transform.translate(x, y)
}

///|
pub fn Context::scale(self : Context, sx : Double, sy : Double) -> Unit {
  self.state.transform = self.state.transform.scale(sx, sy)
}

///|
pub fn Context::rotate(self : Context, angle : Double) -> Unit {
  self.state.transform = self.state.transform.rotate(angle)
}

///|
pub fn Context::transform(
  self : Context,
  a : Double, b : Double, c : Double,
  d : Double, e : Double, f : Double,
) -> Unit {
  self.state.transform = self.state.transform.multiply(
    Matrix2D::of(a, b, c, d, e, f),
  )
}

///|
pub fn Context::set_transform(
  self : Context,
  a : Double, b : Double, c : Double,
  d : Double, e : Double, f : Double,
) -> Unit {
  self.state.transform = Matrix2D::of(a, b, c, d, e, f)
}

///|
pub fn Context::reset_transform(self : Context) -> Unit {
  self.state.transform = Matrix2D::identity()
}
```

- [ ] **Step 4: Run tests**

Expected: both pass.

- [ ] **Step 5: `moon fmt`**

---

## Task 19: Context — rect drawing

**Files:**
- Modify: `src/context.mbt`
- Modify: `src/canvas_test.mbt`

- [ ] **Step 1: Failing blackbox test**

Append to `src/canvas_test.mbt`:
```moonbit
///|
test "fill_rect writes red pixels" {
  let canvas = @canvas.Canvas::new(4, 4, antialias=false)
  let ctx = canvas.context()
  ctx.set_fill_style(@canvas.Color::rgb(255, 0, 0))
  ctx.fill_rect(1.0, 1.0, 2.0, 2.0)
  // center pixel (2, 2)
  let px = canvas.pixels
  inspect(px[(2 * 4 + 2) * 4], content="b'\\xff'")
  inspect(px[(2 * 4 + 2) * 4 + 3], content="b'\\xff'")
  // corner pixel (0, 0) untouched
  inspect(px[0], content="b'\\x00'")
}

///|
test "clear_rect zeroes a region" {
  let canvas = @canvas.Canvas::new(2, 2)
  // Pre-fill canvas with opaque white.
  for i in 0..<(2 * 2) {
    canvas.pixels[i * 4] = b'\xFF'
    canvas.pixels[i * 4 + 1] = b'\xFF'
    canvas.pixels[i * 4 + 2] = b'\xFF'
    canvas.pixels[i * 4 + 3] = b'\xFF'
  }
  let ctx = canvas.context()
  ctx.clear_rect(0.0, 0.0, 1.0, 1.0)
  inspect(canvas.pixels[0], content="b'\\x00'")
  inspect(canvas.pixels[3], content="b'\\x00'")
  inspect(canvas.pixels[(1 * 2 + 1) * 4], content="b'\\xff'")
}
```

- [ ] **Step 2: Run — fails**

- [ ] **Step 3: Implement**

Append to `src/context.mbt`:
```moonbit
///|
pub fn Context::fill_rect(
  self : Context, x : Double, y : Double, w : Double, h : Double,
) -> Unit {
  let path = Path2D::new()
  path.rect(x, y, w, h)
  self.fill_path(path)
}

///|
pub fn Context::stroke_rect(
  self : Context, x : Double, y : Double, w : Double, h : Double,
) -> Unit {
  let path = Path2D::new()
  path.rect(x, y, w, h)
  self.stroke_path(path)
}

///|
pub fn Context::clear_rect(
  self : Context, x : Double, y : Double, w : Double, h : Double,
) -> Unit {
  let polylines = flatten(
    [
      PathCmd::MoveTo(x, y),
      PathCmd::LineTo(x + w, y),
      PathCmd::LineTo(x + w, y + h),
      PathCmd::LineTo(x, y + h),
      PathCmd::Close,
    ],
    self.state.transform,
    0.25,
  )
  clear_polylines(self.canvas.pixels, self.canvas.width, self.canvas.height, polylines)
}

///|
pub fn Context::fill_path(self : Context, path : Path2D) -> Unit {
  let polylines = flatten(path.commands, self.state.transform, 0.25)
  fill_polylines(
    self.canvas.pixels,
    self.canvas.width,
    self.canvas.height,
    polylines,
    self.state.fill_style,
    self.state.global_alpha,
    self.canvas.antialias,
  )
}

///|
pub fn Context::stroke_path(self : Context, path : Path2D) -> Unit {
  let polylines = flatten(path.commands, self.state.transform, 0.25)
  stroke_polylines(
    self.canvas.pixels,
    self.canvas.width,
    self.canvas.height,
    polylines,
    self.state.stroke_style,
    self.state.line_width,
    self.state.global_alpha,
    self.canvas.antialias,
  )
}
```

Add `clear_polylines` to `src/raster.mbt`:
```moonbit
///|
/// Zero every pixel inside a set of polylines. Used by `clear_rect` and
/// friends. Takes the same non-zero-winding coverage approach but overwrites
/// with 0 instead of blending.
pub fn clear_polylines(
  pixels : FixedArray[Byte],
  width : Int,
  height : Int,
  polylines : Array[Array[(Double, Double)]],
) -> Unit {
  let edges = build_edges(polylines)
  if edges.length() == 0 {
    return
  }
  let mut y_min = height
  let mut y_max = 0
  for e in edges {
    if e.y_top < y_min {
      y_min = e.y_top
    }
    if e.y_bot > y_max {
      y_max = e.y_bot
    }
  }
  if y_min < 0 {
    y_min = 0
  }
  if y_max > height {
    y_max = height
  }
  for y in y_min..<y_max {
    let active : Array[(Double, Int)] = []
    for e in edges {
      if e.y_top <= y && y < e.y_bot {
        active.push(
          (e.x + e.dx * (y.to_double() + 0.5 - e.y_top.to_double()), e.winding),
        )
      }
    }
    active.sort_by(fn(a, b) {
      if a.0 < b.0 {
        -1
      } else if a.0 > b.0 {
        1
      } else {
        0
      }
    })
    let mut winding = 0
    let mut prev_x = 0.0
    for crossing in active {
      let (x, w) = crossing
      if winding != 0 {
        let x0 = if prev_x < 0.0 { 0.0 } else { prev_x }
        let x1 = if x > width.to_double() { width.to_double() } else { x }
        let ix0 = x0.ceil().to_int()
        let ix1 = x1.ceil().to_int()
        for xp in ix0..<ix1 {
          let offset = (y * width + xp) * 4
          pixels[offset] = b'\x00'
          pixels[offset + 1] = b'\x00'
          pixels[offset + 2] = b'\x00'
          pixels[offset + 3] = b'\x00'
        }
      }
      winding = winding + w
      prev_x = x
    }
  }
}
```

- [ ] **Step 4: Run tests**

Run: `moon test --target js`
Expected: green.

- [ ] **Step 5: `moon fmt`**

---

## Task 20: Context — path API & fill/stroke

**Files:**
- Modify: `src/context.mbt`
- Modify: `src/canvas_test.mbt`

- [ ] **Step 1: Failing test**

Append to `src/canvas_test.mbt`:
```moonbit
///|
test "begin_path + line_to + fill renders a triangle" {
  let canvas = @canvas.Canvas::new(8, 8, antialias=false)
  let ctx = canvas.context()
  ctx.set_fill_style(@canvas.Color::rgb(0, 0, 255))
  ctx.begin_path()
  ctx.move_to(0.0, 0.0)
  ctx.line_to(8.0, 0.0)
  ctx.line_to(0.0, 8.0)
  ctx.close_path()
  ctx.fill()
  // (0,0) filled (blue)
  inspect(canvas.pixels[0 + 2], content="b'\\xff'")
  // (7,7) not filled
  inspect(canvas.pixels[(7 * 8 + 7) * 4 + 3], content="b'\\x00'")
}
```

- [ ] **Step 2: Run — fails**

- [ ] **Step 3: Implement the path API on Context**

Append to `src/context.mbt`:
```moonbit
///|
pub fn Context::begin_path(self : Context) -> Unit {
  self.current_path = Path2D::new()
}

///|
pub fn Context::close_path(self : Context) -> Unit {
  self.current_path.close()
}

///|
pub fn Context::move_to(self : Context, x : Double, y : Double) -> Unit {
  self.current_path.move_to(x, y)
}

///|
pub fn Context::line_to(self : Context, x : Double, y : Double) -> Unit {
  self.current_path.line_to(x, y)
}

///|
pub fn Context::quadratic_curve_to(
  self : Context, cpx : Double, cpy : Double, x : Double, y : Double,
) -> Unit {
  self.current_path.quadratic_curve_to(cpx, cpy, x, y)
}

///|
pub fn Context::bezier_curve_to(
  self : Context,
  cp1x : Double, cp1y : Double,
  cp2x : Double, cp2y : Double,
  x : Double, y : Double,
) -> Unit {
  self.current_path.bezier_curve_to(cp1x, cp1y, cp2x, cp2y, x, y)
}

///|
pub fn Context::arc(
  self : Context,
  x : Double, y : Double, radius : Double,
  start_angle : Double, end_angle : Double,
  counterclockwise~ : Bool = false,
) -> Unit {
  self.current_path.arc(
    x, y, radius, start_angle, end_angle, counterclockwise~,
  )
}

///|
pub fn Context::rect(
  self : Context, x : Double, y : Double, w : Double, h : Double,
) -> Unit {
  self.current_path.rect(x, y, w, h)
}

///|
pub fn Context::fill(self : Context) -> Unit {
  self.fill_path(self.current_path)
}

///|
pub fn Context::stroke(self : Context) -> Unit {
  self.stroke_path(self.current_path)
}
```

- [ ] **Step 4: Run tests**

Expected: green.

- [ ] **Step 5: `moon fmt && moon info`**

---

## Task 21: Text — measure_text & fill_text via @font.rasterize_glyph

**Files:**
- Create: `src/text.mbt`
- Create: `src/text_test.mbt`

- [ ] **Step 1: Find a TTF fixture**

Before writing the test, locate a small TTF suitable for embedding. Check:
```
ls ~/ghq/github.com/mizchi/font/tests 2>/dev/null
ls ~/ghq/github.com/mizchi/font/fixtures 2>/dev/null
ls ~/ghq/github.com/mizchi/font/src 2>/dev/null | grep fixture
find ~/ghq/github.com/mizchi/font -name "*.ttf" | head -3
```
Pick the smallest `.ttf` with ASCII coverage. Copy it into `~/ghq/github.com/mizchi/canvas-mbt/src/fixtures/tiny.ttf` (create the directory first). Record the exact path you chose so later tasks can reproduce.

If no TTF is small enough (<50 KB is ideal), create `src/fixtures/` and download an SIL-OFL font like Inter Regular (CC licensed) into it.

- [ ] **Step 2: Write failing text blackbox test**

`src/text_test.mbt`:
```moonbit
///|
/// Loads the bundled TTF fixture via embed_bytes (manually maintained list).
fn load_fixture_font() -> @font.TTFont {
  let bytes = fixture_bytes()
  match @font.parse_font(bytes) {
    Some(f) => f
    None => abort("failed to parse fixture font")
  }
}

///|
/// The fixture bytes are provided by a generated helper.
/// Task 21 initially hard-codes a tiny embedded font via a literal Bytes value.
/// Replace with a richer fixture in a follow-up.
fn fixture_bytes() -> Bytes {
  // PLACEHOLDER: read the bundled tiny.ttf and paste its bytes here using
  // `moon run scripts/embed_fixture.mbt` OR use @fs in a non-js target. For
  // v0, the simplest path is to embed the TTF as a byte literal generated
  // from xxd output — fill this in during Step 3 below.
  b""
}

///|
test "measure_text returns positive width for real text" {
  let font = load_fixture_font()
  let canvas = @canvas.Canvas::new(64, 32)
  let ctx = canvas.context()
  ctx.set_font(font, 16.0)
  let m = ctx.measure_text("Hi")
  inspect(m.width > 0.0, content="true")
  inspect(m.ascent > 0.0, content="true")
}

///|
test "fill_text writes at least one non-zero alpha pixel" {
  let font = load_fixture_font()
  let canvas = @canvas.Canvas::new(64, 32)
  let ctx = canvas.context()
  ctx.set_font(font, 16.0)
  ctx.set_fill_style(@canvas.Color::rgb(0, 0, 0))
  ctx.fill_text("Hi", 4.0, 20.0)
  let mut non_zero = 0
  for i in 0..<(64 * 32) {
    if canvas.pixels[i * 4 + 3] > b'\x00' {
      non_zero = non_zero + 1
    }
  }
  inspect(non_zero > 0, content="true")
}
```

- [ ] **Step 3: Embed the fixture bytes**

Run once to generate the byte literal (this is a throwaway helper, not a committed script):
```bash
python3 -c 'import sys
p = "src/fixtures/tiny.ttf"
data = open(p, "rb").read()
out = []
for i, b in enumerate(data):
    if i % 16 == 0 and i != 0:
        out.append("\n    ")
    out.append(f"\\x{b:02x}")
print("  b\"" + "".join(out) + "\"")' > /tmp/tiny_ttf_literal.txt
wc -l /tmp/tiny_ttf_literal.txt
head -4 /tmp/tiny_ttf_literal.txt
```
Paste the output into `fixture_bytes()` replacing the `b""` placeholder. If the file is larger than ~30 KB, consider using a smaller TTF instead. The final `fixture_bytes()` should look like:
```moonbit
fn fixture_bytes() -> Bytes {
  b"\x00\x01\x00\x00..." // truncated
}
```

- [ ] **Step 4: Implement `text.mbt`**

```moonbit
///|
/// Text metrics returned from `Context::measure_text`.
pub struct TextMetrics {
  width : Double
  ascent : Double
  descent : Double
} derive(Show)

///|
pub fn Context::measure_text(self : Context, text : String) -> TextMetrics {
  match self.state.font {
    None =>
      // No font set — return zero metrics rather than raising, matching
      // Canvas2D where a missing font uses the default sans-serif.
      { width: 0.0, ascent: 0.0, descent: 0.0 }
    Some(font) => {
      let size = self.state.font_size
      let width = font.measure_text(text, size)
      let ascent = font.ascent.to_double() /
        font.units_per_em.to_double() *
        size
      let descent = -font.descent.to_double() /
        font.units_per_em.to_double() *
        size
      { width, ascent, descent }
    }
  }
}

///|
/// Advance cursor for a single codepoint; returns the advance width in pixels.
fn advance_for(font : @font.TTFont, cp : Int, size : Double) -> Double {
  let gid = font.glyph_index(cp)
  if gid >= font.advance_widths.length() {
    0.0
  } else {
    font.advance_widths[gid].to_double() /
      font.units_per_em.to_double() *
      size
  }
}

///|
pub fn Context::fill_text(
  self : Context, text : String, x : Double, y : Double,
) -> Unit {
  let font = match self.state.font {
    None => return
    Some(f) => f
  }
  let size = self.state.font_size
  let color = self.state.fill_style
  let global_alpha = self.state.global_alpha
  let pixels = self.canvas.pixels
  let cw = self.canvas.width
  let ch = self.canvas.height
  // Translate to destination using current transform (axis-aligned only for v0).
  let mut pen_x = x
  let pen_y = y
  for cp in text {
    let codepoint = cp.to_int()
    match @font.rasterize_glyph(font, codepoint, size) {
      None => ()
      Some(bitmap) => {
        let (dest_x, dest_y) = self.state.transform.transform_point(pen_x, pen_y)
        let dst_x0 = dest_x.floor().to_int()
        let dst_y0 = (dest_y - bitmap.height.to_double()).floor().to_int()
        blit_glyph(
          pixels, cw, ch, bitmap, dst_x0, dst_y0, color, global_alpha,
        )
      }
    }
    pen_x = pen_x + advance_for(font, codepoint, size)
  }
}

///|
/// Tints a grayscale/alpha glyph bitmap with `color` and blends via source-over.
fn blit_glyph(
  pixels : FixedArray[Byte],
  canvas_w : Int,
  canvas_h : Int,
  glyph : @font.GlyphBitmap,
  dst_x : Int,
  dst_y : Int,
  color : Color,
  global_alpha : Double,
) -> Unit {
  let gw = glyph.width
  let gh = glyph.height
  for gy in 0..<gh {
    let py = dst_y + gy
    if py < 0 || py >= canvas_h {
      continue
    }
    for gx in 0..<gw {
      let px = dst_x + gx
      if px < 0 || px >= canvas_w {
        continue
      }
      let src_offset = (gy * gw + gx) * 4
      // @font rasterizer produces white glyphs with alpha — use R channel or
      // the alpha channel (they are equal for a single-colored output).
      let a_int = glyph.pixels[src_offset + 3]
      if a_int == 0 {
        continue
      }
      // Scale to 0..=256 for blend_over.
      let coverage = (a_int * 256 / 255)
      blend_over(pixels, (py * canvas_w + px) * 4, color, coverage, global_alpha)
    }
  }
}
```

- [ ] **Step 5: Run tests**

Run: `moon test --target js`
Expected: both text tests pass. If `parse_font` is named differently, consult `moon doc '@font.parse_font'`.

- [ ] **Step 6: `moon fmt && moon info`**

---

## Task 22: Image ops — nearest + bilinear sampler

**Files:**
- Create: `src/image_ops.mbt`
- Create: `src/image_ops_test.mbt`

- [ ] **Step 1: Failing blackbox test**

`src/image_ops_test.mbt`:
```moonbit
///|
test "draw_image nearest 2x2 -> 4x4" {
  let src : @image.ImageData = {
    width: 2,
    height: 2,
    data: b"\xff\x00\x00\xff\x00\xff\x00\xff\x00\x00\xff\xff\xff\xff\x00\xff",
  }
  let canvas = @canvas.Canvas::new(4, 4, antialias=false)
  let ctx = canvas.context()
  ctx.draw_image(src, 0.0, 0.0, scale=Some((2.0, 2.0)), smoothing=false)
  // top-left pixel should be red (255, 0, 0, 255)
  inspect(canvas.pixels[0], content="b'\\xff'")
  inspect(canvas.pixels[1], content="b'\\x00'")
  inspect(canvas.pixels[2], content="b'\\x00'")
  inspect(canvas.pixels[3], content="b'\\xff'")
  // bottom-right should be yellow
  let i = (3 * 4 + 3) * 4
  inspect(canvas.pixels[i], content="b'\\xff'")
  inspect(canvas.pixels[i + 1], content="b'\\xff'")
  inspect(canvas.pixels[i + 2], content="b'\\x00'")
}
```

- [ ] **Step 2: Run — fails**

- [ ] **Step 3: Implement `image_ops.mbt`**

```moonbit
///|
pub fn draw_image_raw(
  pixels : FixedArray[Byte],
  dst_w : Int,
  dst_h : Int,
  src : @image.ImageData,
  dst_x : Double,
  dst_y : Double,
  scale_x : Double,
  scale_y : Double,
  src_x : Double,
  src_y : Double,
  src_w : Double,
  src_h : Double,
  matrix : Matrix2D,
  global_alpha : Double,
  smoothing : Bool,
) -> Unit {
  let out_w = src_w * scale_x
  let out_h = src_h * scale_y
  // Axis-aligned path: sample per destination pixel.
  let (tl_x, tl_y) = matrix.transform_point(dst_x, dst_y)
  let (br_x, br_y) = matrix.transform_point(dst_x + out_w, dst_y + out_h)
  let x_min = if tl_x < br_x { tl_x } else { br_x }
  let x_max = if tl_x < br_x { br_x } else { tl_x }
  let y_min = if tl_y < br_y { tl_y } else { br_y }
  let y_max = if tl_y < br_y { br_y } else { tl_y }
  let ix0 = x_min.floor().to_int()
  let ix1 = x_max.ceil().to_int()
  let iy0 = y_min.floor().to_int()
  let iy1 = y_max.ceil().to_int()
  let scale_u = src_w / (x_max - x_min)
  let scale_v = src_h / (y_max - y_min)
  for py in iy0..<iy1 {
    if py < 0 || py >= dst_h {
      continue
    }
    for px in ix0..<ix1 {
      if px < 0 || px >= dst_w {
        continue
      }
      let u = (px.to_double() + 0.5 - x_min) * scale_u + src_x
      let v = (py.to_double() + 0.5 - y_min) * scale_v + src_y
      let color = if smoothing {
        sample_bilinear(src, u, v)
      } else {
        sample_nearest(src, u, v)
      }
      let offset = (py * dst_w + px) * 4
      blend_over(pixels, offset, color, 256, global_alpha)
    }
  }
}

///|
fn sample_nearest(img : @image.ImageData, u : Double, v : Double) -> Color {
  let x = u.floor().to_int()
  let y = v.floor().to_int()
  if x < 0 || x >= img.width || y < 0 || y >= img.height {
    Color::transparent()
  } else {
    let o = (y * img.width + x) * 4
    let r = img.data[o].to_int()
    let g = img.data[o + 1].to_int()
    let b = img.data[o + 2].to_int()
    let a = img.data[o + 3].to_int().to_double() / 255.0
    { r, g, b, a }
  }
}

///|
fn sample_bilinear(img : @image.ImageData, u : Double, v : Double) -> Color {
  let x0 = u.floor().to_int()
  let y0 = v.floor().to_int()
  let fx = u - x0.to_double()
  let fy = v - y0.to_double()
  let c00 = sample_nearest(img, x0.to_double() + 0.5, y0.to_double() + 0.5)
  let c10 = sample_nearest(img, (x0 + 1).to_double() + 0.5, y0.to_double() + 0.5)
  let c01 = sample_nearest(img, x0.to_double() + 0.5, (y0 + 1).to_double() + 0.5)
  let c11 = sample_nearest(img, (x0 + 1).to_double() + 0.5, (y0 + 1).to_double() + 0.5)
  let w00 = (1.0 - fx) * (1.0 - fy)
  let w10 = fx * (1.0 - fy)
  let w01 = (1.0 - fx) * fy
  let w11 = fx * fy
  let r = (c00.r.to_double() * w00
    + c10.r.to_double() * w10
    + c01.r.to_double() * w01
    + c11.r.to_double() * w11).to_int()
  let g = (c00.g.to_double() * w00
    + c10.g.to_double() * w10
    + c01.g.to_double() * w01
    + c11.g.to_double() * w11).to_int()
  let b = (c00.b.to_double() * w00
    + c10.b.to_double() * w10
    + c01.b.to_double() * w01
    + c11.b.to_double() * w11).to_int()
  let a = c00.a * w00 + c10.a * w10 + c01.a * w01 + c11.a * w11
  { r, g, b, a }
}
```

- [ ] **Step 4: Add `Context::draw_image`**

Append to `src/context.mbt`:
```moonbit
///|
pub fn Context::draw_image(
  self : Context,
  image : @image.ImageData,
  dx : Double,
  dy : Double,
  scale~ : (Double, Double)? = None,
  src_rect~ : (Double, Double, Double, Double)? = None,
  smoothing~ : Bool = true,
) -> Unit {
  let (sx, sy, sw, sh) = match src_rect {
    Some((a, b, c, d)) => (a, b, c, d)
    None => (0.0, 0.0, image.width.to_double(), image.height.to_double())
  }
  let (scale_x, scale_y) = match scale {
    Some((a, b)) => (a, b)
    None => (1.0, 1.0)
  }
  draw_image_raw(
    self.canvas.pixels,
    self.canvas.width,
    self.canvas.height,
    image,
    dx, dy, scale_x, scale_y,
    sx, sy, sw, sh,
    self.state.transform,
    self.state.global_alpha,
    smoothing,
  )
}
```

- [ ] **Step 5: Run tests**

Run: `moon test --target js`
Expected: nearest test passes. Bilinear path is exercised by later integration tests.

- [ ] **Step 6: `moon fmt && moon info`**

---

## Task 23: README doc test (Getting Started)

**Files:**
- Create: `src/README.mbt.md`

- [ ] **Step 1: Write the doc test**

```markdown
# canvas-mbt

Pure-MoonBit headless 2D canvas rasterizer. Mirrors a subset of the HTML
`CanvasRenderingContext2D` API and emits PNG via `mizchi/image`.

## Getting Started

```mbt
test {
  let canvas = @canvas.Canvas::new(200, 100)
  let ctx = canvas.context()
  ctx.set_fill_style(@canvas.Color::rgb(255, 0, 0))
  ctx.fill_rect(10.0, 10.0, 50.0, 50.0)
  // Convert to PNG bytes.
  let _png : Bytes = canvas.to_png()
  inspect(canvas.width, content="200")
}
```
```

- [ ] **Step 2: Run doc tests**

Run: `moon test --target js`
Expected: the doc test compiles and passes.

- [ ] **Step 3: `moon fmt`**

---

## Task 24: Cross-target build sanity

**Files:** none — verification only.

- [ ] **Step 1: Check all three targets**

Run: `just ci-all`
Expected: all of
- `just ci` (js: `fmt-check`, `info-check`, `check`, `test`)
- `just target=native check test`
- `just target=wasm-gc check test`

are green. Fix anything target-specific (most likely: platform-specific stdlib surface, `Bytes` conversion gotchas). If any test is too slow on one target, mark it `@target(...)` via file suffix.

If a target fails because a stdlib function has changed, investigate with `moon doc` and patch — do NOT conditionalize the file by target unless absolutely necessary.

- [ ] **Step 2: Snapshot any rebased test expectations**

If targets differ in `Show`-formatted numbers (rare with `inspect`), split the test into per-target files via `options(targets: ...)` in `src/moon.pkg`. This is a last resort — first confirm the underlying numbers are identical.

---

## Task 25: GitHub Actions workflow

**Files:**
- Create: `.github/workflows/ci.yml`

- [ ] **Step 1: Write the workflow**

```yaml
name: CI

on:
  push:
    branches:
      - main
  pull_request:

permissions:
  contents: read

concurrency:
  group: ${{ github.workflow }}-${{ github.ref }}
  cancel-in-progress: true

jobs:
  lint:
    runs-on: ubuntu-latest
    steps:
      - name: Checkout
        uses: actions/checkout@v5
      - name: Setup just
        uses: extractions/setup-just@v3
      - name: Install MoonBit CLI
        run: |
          curl -fsSL https://cli.moonbitlang.com/install/unix.sh | bash
          echo "$HOME/.moon/bin" >> "$GITHUB_PATH"
      - name: Moon version
        run: moon version --all
      - name: Moon update
        run: moon update
      - name: Verify format
        run: just fmt-check
      - name: Verify generated interfaces
        run: just info-check

  test:
    strategy:
      fail-fast: false
      matrix:
        include:
          - os: ubuntu-latest
            target: js
          - os: ubuntu-latest
            target: native
          - os: ubuntu-latest
            target: wasm-gc
    runs-on: ${{ matrix.os }}
    steps:
      - name: Checkout
        uses: actions/checkout@v5
      - name: Setup just
        uses: extractions/setup-just@v3
      - name: Install MoonBit CLI
        run: |
          curl -fsSL https://cli.moonbitlang.com/install/unix.sh | bash
          echo "$HOME/.moon/bin" >> "$GITHUB_PATH"
      - name: Moon version
        run: moon version --all
      - name: Moon update
        run: moon update
      - name: Moon check
        run: just target=${{ matrix.target }} check
      - name: Moon test
        run: just target=${{ matrix.target }} test
```

- [ ] **Step 2: Sanity-check locally**

Run: `just fmt-check && just info-check`
Expected: both succeed.

---

## Task 26: README at repo root

**Files:**
- Create: `README.md`

- [ ] **Step 1: Write repo-level README**

```markdown
# canvas-mbt

Pure-MoonBit headless 2D canvas rasterizer that mirrors the HTML
`CanvasRenderingContext2D` API and outputs PNG via
[`mizchi/image`](https://github.com/mizchi/image-mbt). Designed for embedding
into [`mizchi/crater`](https://github.com/mizchi/crater).

- **Targets:** js, native, wasm-gc
- **Deps:** `mizchi/font`, `mizchi/image`
- **No FFI.** Pure MoonBit throughout.

See [`src/README.mbt.md`](src/README.mbt.md) for the full Getting Started
walkthrough (also executed as a doc test).
```

- [ ] **Step 2: No test run needed.**

---

## Task 27: Coverage verification

**Files:** none — verification only.

- [ ] **Step 1: Generate coverage**

Run: `moon coverage analyze --package canvas > uncovered.log ; cat uncovered.log`
Expected: the critical modules (`raster.mbt`, `blend.mbt`, `path.mbt`) hit
**≥ 85 %**, the rest **≥ 70 %**. Add targeted tests for any gap until the
targets are satisfied.

- [ ] **Step 2: Delete `uncovered.log` before committing**

Run: `rm uncovered.log`

- [ ] **Step 3: Re-run `just release-check`**

Expected: green.

---

## Task 28: release-check across all targets

**Files:** none — verification only.

- [ ] **Step 1: Run full release check**

Run: `just release-check-all`
Expected: green on all three targets. This is the gate before the first
commit.

- [ ] **Step 2: Fix any fallout**

Any failure here must be resolved by editing source files, not by weakening
the check. Document non-obvious fixes inline in the offending file.

---

## Task 29: Hook up to crater (smoke test)

**Files:** none — verification only. Outside this repo.

- [ ] **Step 1: In a scratch directory, verify the public API compiles against crater**

Run:
```bash
cd /tmp
mkdir -p canvas-mbt-smoke && cd canvas-mbt-smoke
cat > moon.mod.json <<'JSON'
{
  "name": "smoke/canvas",
  "version": "0.1.0",
  "deps": { "mizchi/canvas": { "path": "../../ghq/github.com/mizchi/canvas-mbt" } },
  "source": "src"
}
JSON
mkdir -p src
cat > src/moon.pkg <<'PKG'
import {
  "mizchi/canvas" @cv,
}
PKG
cat > src/main.mbt <<'MBT'
fn main {
  let canvas = @cv.Canvas::new(32, 32)
  let ctx = canvas.context()
  ctx.set_fill_style(@cv.Color::rgb(10, 20, 30))
  ctx.fill_rect(0.0, 0.0, 32.0, 32.0)
  println(canvas.to_image_data().data.length())
}
MBT
moon check --target js
```
Expected: exit 0. If the `path` dep form is unsupported in the current moon
version, skip this task and rely on CI. Otherwise, verify that the API shape
matches what crater will want.

- [ ] **Step 2: Clean up the scratch dir**

Run: `rm -rf /tmp/canvas-mbt-smoke`

---

## Task 30: Initialize git and commit

**Files:** none — repo initialization only.

- [ ] **Step 1: Initialize git**

Run:
```bash
cd ~/ghq/github.com/mizchi/canvas-mbt
git init
```

- [ ] **Step 2: Stage everything except build artifacts**

Run:
```bash
git add .gitignore moon.mod.json justfile \
        docs \
        src \
        .github \
        README.md
git status
```
Expected: clean list — no `_build`, `target`, or `.mooncakes`.

- [ ] **Step 3: Create initial commit**

Run:
```bash
git commit -m "$(cat <<'EOF'
Initial canvas-mbt v0 implementation

Pure-MoonBit 2D rasterizer with source-over blending, 4x4 supersample AA,
non-zero winding scanline filler, text rendering via mizchi/font, and PNG
output via mizchi/image. Targets js, native, wasm-gc.

See docs/superpowers/specs/2026-04-11-canvas-mbt-design.md and
docs/superpowers/plans/2026-04-11-canvas-mbt.md for the spec and plan.

Co-Authored-By: Claude Opus 4.6 (1M context) <noreply@anthropic.com>
EOF
)"
```

- [ ] **Step 4: Final `git status` sanity**

Run: `git status`
Expected: `nothing to commit, working tree clean`.

- [ ] **Step 5: Create GitHub remote**

Only if the user explicitly asks; otherwise stop here and report completion
with the commit hash.

---

## Self-Review Notes

**Spec coverage:**
- Goals — Canvas + Context + PNG — Tasks 1, 11, 12, 19, 20, 21, 22, 23.
- Non-goals — explicitly excluded in tasks (no gradients, no arbitrary clip,
  no dash, butt/miter fixed). ✓
- `mizchi/font` dependency — Task 21.
- `mizchi/image` dependency — Tasks 1, 11.
- Three-target support — Tasks 24, 25, 28.
- Testing strategy (color/matrix/path/raster/blend/canvas/text/image_ops/doc) —
  Tasks 2-5, 6, 7-9, 13-16, 19-23.
- Coverage targets — Task 27.
- Single MoonBit package — enforced by plan layout; no subdirectories under
  `src/`.
- `FixedArray[Byte]` internal / `Bytes` boundary — Tasks 11, 13, 19.
- Arc via cubic bezier — Task 8.
- Flatness 0.25 px — Task 9.
- Source-over with coverage × global_alpha — Task 13.
- 4×4 supersample AA — Task 15.
- Stroke via polygon offset — Task 16.
- draw_image nearest + bilinear — Task 22.
- README.mbt.md doc test — Task 23.

**Open risks called out in the plan:**
- Task 14 assumes `Array.sort_by(cmp)` exists in the standard library; if the
  name differs, the executor must locate the current sort API via
  `moon doc 'Array::sort'` and adapt without weakening the scanline logic.
- Task 21 Step 3 embeds a TTF as a byte literal — if the fixture is large, the
  executor should swap to a smaller font (e.g. a stripped subset). The
  fallback is documented in the task.
- Task 29 depends on whether `deps: { name: { path: ... } }` is supported in
  the current moon CLI — the task is tagged best-effort.

**Type consistency check:** Every public method named on `Context` in later
tasks (`fill_rect`, `fill_path`, `stroke_path`, `fill`, `stroke`, `draw_image`,
`fill_text`, `measure_text`, `save`, `restore`, transforms) is defined in
either Task 17, 18, 19, 20, 21, or 22. `Color`, `Matrix2D`, `Path2D`,
`DrawState`, `Canvas`, `Context`, `TextAlign`, `TextBaseline`, and
`TextMetrics` all have a single definition site. `fill_polylines`,
`stroke_polylines`, `clear_polylines`, `blend_over`, `flatten`, and
`draw_image_raw` signatures are consistent across call sites.
