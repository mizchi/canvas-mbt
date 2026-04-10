# canvas-mbt

Pure-MoonBit headless 2D canvas rasterizer that mirrors the HTML
`CanvasRenderingContext2D` API and outputs PNG via
[`mizchi/image`](https://github.com/mizchi/image-mbt). Designed for embedding
into [`mizchi/crater`](https://github.com/mizchi/crater).

- **Targets:** js, native, wasm-gc
- **Deps:** `mizchi/font`, `mizchi/image`
- **No FFI in canvas-mbt itself.** Pure MoonBit throughout; the transitive
  zlib dependency links against the system `libz` on the native target only.

See [`src/README.mbt.md`](src/README.mbt.md) for the full Getting Started
walkthrough (also executed as a doc test).

## Quick start

```moonbit
test {
  let canvas = @canvas.Canvas::new(200, 100)
  let ctx = canvas.context()
  ctx.set_fill_style(@canvas.Color::rgb(255, 0, 0))
  ctx.fill_rect(10.0, 10.0, 50.0, 50.0)
  let _png : Bytes = canvas.to_png()
  inspect(canvas.width, content="200")
}
```

## Development

```bash
just           # check + test (js target)
just test      # run tests
just check     # type check with --deny-warn
just ci-all    # check + test on js, native, and wasm-gc
```
