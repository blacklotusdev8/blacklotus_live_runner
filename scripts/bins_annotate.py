#!/usr/bin/env python3
"""Make a device-free bin's output readable: one damage list per probe, and a void row is not a red cell.

Two things went wrong reading the trojan/pirate reds at b4135d5f on 2026-12-08, and both are in the output rather
than in the code that produced it:

- The same damage list was printed against every cell of a probe. Five ids repeated on five cells read like each cell
  was hit by leftovers from the previous probe, and an hour went into explaining cells that were never hit at all. The
  list is one cast's damage, so it is printed once, as [DAMAGE], and the cell lines point at it.
- A cell whose monster could not be spawned (an earlier probe's mob still standing on it) was scored as a failed cell.
  It is not a measurement of that cell and it is not a shape finding: the probe never existed. Those lines are marked
  [VOID] and the bin's verdict is VOID, which is not PASS - the field was not clear, so the run cannot be read.

Usage: bins_annotate.py <bin-output.txt>   (rewrites in place; exit 0 = readable, 3 = void, 2 = bad usage)
"""
import re
import sys

DAMAGE = re.compile(r"damage landed on (\[.*?\])\s*$")
PROBE = re.compile(r"every cell is a distinct monster")
TAG = re.compile(r"^\[E2E[^\]]*\]\s+(PASS|FAIL|KNOWN-BUG|VOID)\s+")


def annotate(lines):
    out, voids = [], []
    probe = 0
    printed = set()  # (skill, probe) pairs whose damage list has been printed
    last_list = None
    for line in lines:
        if PROBE.search(line):
            probe += 1
            last_list = None
        if "no new spawn record" in line:
            voids.append(line)
            out.append(line)
            cell = re.search(r"cell \((\-?\d+),(\-?\d+)\)", line)
            skill = TAG.sub("", line).split(":")[0]
            out.append(
                "[VOID] %s: never spawned%s - the field was not clear, so this cell is not a measurement and not a shape finding"
                % (skill, "" if not cell else " at (%s,%s)" % cell.groups())
            )
            continue
        m = DAMAGE.search(line)
        if m:
            lst = m.group(1)
            # "[E2E-TT] FAIL 17260 Rosa Sword: cell (5,3) ..." -> "17260 Rosa Sword"
            skill = TAG.sub("", line).split(":")[0]
            key = (skill, probe)
            if lst == last_list:
                line = line[: m.start()] + "damage list: see [DAMAGE] above" + line[m.end():]
            else:
                printed.add(key)
                out.append("[DAMAGE] %s: cast damaged %s" % (skill, lst))
                last_list = lst
                line = line[: m.start()] + "damage list: see [DAMAGE] above" + line[m.end():]
        out.append(line)
    return out, voids


def main(argv):
    if len(argv) != 2:
        print(__doc__.strip().splitlines()[-1], file=sys.stderr)
        return 2
    path = argv[1]
    with open(path, encoding="utf-8", errors="replace") as f:
        lines = f.read().splitlines()
    out, voids = annotate(lines)
    if voids:
        out.append("")
        out.append("[BATCH] VOID: %d cell(s) were never spawned - the probe's field was not clear, so this bin's cells are not measurements. Fix the field, do not read the reds." % len(voids))
    with open(path, "w", encoding="utf-8") as f:
        f.write("\n".join(out) + "\n")
    print("%s: %d line(s), %d void cell(s)" % (path, len(out), len(voids)))
    return 3 if voids else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
