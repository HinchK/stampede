#!/usr/bin/env python3
"""Read and edit seat kind/model/effort in swarm.config.toml, line by line."""

import re
import shutil
import sys
import tomllib

from setup import cost_tier, toml_value


def chain(seat):
    kinds = seat.get("kinds")
    if isinstance(kinds, list) and kinds:
        return kinds
    return [seat.get("default_kind", "agy")]


def show(path):
    with open(path, "rb") as handle:
        seats = tomllib.load(handle).get("seats", {})
    for key, seat in seats.items():
        if seat.get("enabled", True):
            print("|".join([key, seat.get("name", key), " ".join(chain(seat)),
                            str(seat.get("model", "auto")), str(seat.get("effort", "")),
                            str(seat.get("role", ""))]))


def block(lines, key):
    head = re.compile(r"\s*\[\s*seats\s*\.\s*" + re.escape(key) + r"\s*\]\s*(#.*)?")
    start = next((i for i, line in enumerate(lines) if head.fullmatch(line.rstrip("\n"))), None)
    if start is None:
        raise ValueError(f"no [seats.{key}] table")
    end = next((i for i in range(start + 1, len(lines)) if re.match(r"\s*\[", lines[i])), len(lines))
    return start, end


def find(lines, key, field):
    start, end = block(lines, key)
    pattern = re.compile(r"\s*" + re.escape(field) + r"\s*=")
    return next((i for i in range(start + 1, end) if pattern.match(lines[i])), None)


def span(lines, i):
    end = i
    if "[" in lines[i].split("=", 1)[1] and "]" not in lines[i]:
        while end + 1 < len(lines) and "]" not in lines[end]:
            end += 1
        end += 1 if "]" in lines[end] else 0
    return end


def put(lines, key, field, value):
    text = f"{field} = {toml_value(value)}\n"
    i = find(lines, key, field)
    if i is not None:
        indent = re.match(r"\s*", lines[i]).group(0)
        note = re.search(r"^[^=]*=\s*(?:\"(?:[^\"\\]|\\.)*\"|'[^']*'|[^#\[\n]*?)(\s+#.*)$", lines[i].rstrip("\n"))
        if note and span(lines, i) == i:
            text = text.rstrip("\n") + note.group(1) + "\n"
        lines[i:span(lines, i) + 1] = [indent + text]
        return
    start, end = block(lines, key)
    at = start + 1
    for j in range(start + 1, end):
        if lines[j].strip() and not lines[j].lstrip().startswith("#"):
            at = j + 1
    if at > 0 and not lines[at - 1].endswith("\n"):
        lines[at - 1] += "\n"
    lines.insert(at, text)


def drop(lines, key, field):
    i = find(lines, key, field)
    if i is not None:
        del lines[i:span(lines, i) + 1]


def edit(path, out, specs):
    with open(path, encoding="utf-8") as handle:
        text = handle.read()
    seats = tomllib.loads(text).get("seats", {})
    lines = text.splitlines(keepends=True)
    for spec in specs:
        key, kind, model, effort = spec.split("\t")
        seat = seats.get(key)
        if seat is None:
            raise ValueError(f"no [seats.{key}] table")
        kinds = chain(seat)
        if kind not in kinds:
            raise ValueError(f"seats.{key} allows kinds {', '.join(kinds)}, not {kind}")
        if not model or any(ch.isspace() for ch in model):
            raise ValueError(f"seats.{key}: model must be one nonempty token")
        if kind != kinds[0]:
            if isinstance(seat.get("kinds"), list):
                put(lines, key, "kinds", [kind, *[k for k in kinds if k != kind]])
            if "default_kind" in seat:
                put(lines, key, "default_kind", kind)
        if model != seat.get("model", "auto"):
            put(lines, key, "model", model)
            put(lines, key, "cost_tier", cost_tier(model))
        if effort != seat.get("effort", ""):
            if effort:
                put(lines, key, "effort", effort)
            else:
                drop(lines, key, "effort")
    result = "".join(lines)
    written = tomllib.loads(result)["seats"]
    for spec in specs:
        key, kind, model, effort = spec.split("\t")
        got = written[key]
        assert (chain(got)[0], got.get("model", "auto"), got.get("effort", "")) == (kind, model, effort), key
    with open(out, "w", encoding="utf-8") as handle:
        handle.write(result)
    shutil.copymode(path, out)


def main(argv):
    if len(argv) >= 2 and argv[0] == "show":
        show(argv[1])
    elif argv and argv[0] == "tiers":
        for model in argv[1:]:
            print(cost_tier(model))
    elif len(argv) >= 3 and argv[0] == "edit":
        edit(argv[1], argv[2], argv[3:])
    else:
        print("usage: seat_models.py show TOML | tiers MODEL... | edit TOML OUT 'key\tkind\tmodel\teffort'...",
              file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv[1:]))
    except (ValueError, OSError, tomllib.TOMLDecodeError) as exc:
        print(f"seat_models: {exc}", file=sys.stderr)
        sys.exit(1)
