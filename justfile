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

bench:
    moon bench --target {{target}}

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
    env -u SDKROOT -u DEVELOPER_DIR -u NIX_CFLAGS_COMPILE -u NIX_LDFLAGS CC=/usr/bin/clang just target=native check test
    just target=wasm-gc check test

ci: fmt-check info-check check test

ci-all:
    just ci
    just target=native check test
    just target=wasm-gc check test
