# examples/demo-repo/lib

## Overview
Tiny bash library used as a fixture target repo for the swarm. Suite: `examples/demo-repo/tests/run_tests.sh`.

## Interface
- `calc_add a b`, `calc_sub a b`, `calc_mul a b`, `calc_div a b`: print the integer result [calc.sh]

## Invariants
- `calc_div` with `b == 0` prints `calc_div: divide by zero` to stderr, returns 1, no stdout; division truncates (10/3 = 3)
- No input validation on the other functions

## Side Effects
- stdout only; stderr on divide by zero

## Verification
- Run: `make -C examples/demo-repo test`
