# AlgebraOfVega.jl

AlgebraOfVega turns AlgebraOfGraphics expressions into interactive Vega-Lite figures for the browser.

[Documentation](https://nsiccha.github.io/AlgebraOfVega.jl/dev/) · [Worked examples](https://nsiccha.github.io/AlgebraOfVega.jl/dev/examples/measurements)

## Installation

The [installer](docs/install.jl) resolves the package and its unregistered dependencies together. From the shell:

```sh
curl -fsSL https://nsiccha.github.io/AlgebraOfVega.jl/dev/install.jl | julia
```

Run it in the Julia environment where you want the package installed. The [Start page](https://nsiccha.github.io/AlgebraOfVega.jl/dev/) supplies a complete first figure with its rendered result.

## Browser test prerequisites

Browser regression tests use `google-chrome` or `chromium` on `PATH`. The view-retention test also needs Node.js on `PATH` to drive Chrome with normal browser time and wait for its result.
