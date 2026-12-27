#!/bin/sh
set -eu
cd "$(dirname "$0")"
out=$(mktemp)
trap 'rm -f "$out"' EXIT
c++ -std=c++17 -Wall -Wextra -Werror -I../firmware/include test_stream.cpp -o "$out"
"$out"
python3 -m unittest test_simulator.py
