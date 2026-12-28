#!/usr/bin/env python3
"""Builds the aircraft database of the tar1090 map from the Mictronics export.

Usage: aircraft-db.py <indexedDB_old folder> <indexedDB folder> <output folder>

Input, both from https://github.com/Mictronics/aircraft-database, made available
under the Open Data Commons Attribution License:
  indexedDB_old: aircrafts.json  {"<hex>": {"r": registration, "t": type,
                                            "f": flags, "d": description}}
                 operators.json  as the page reads it
  indexedDB:     types.json      {"<type>": [long name, description, wake class]}

Output, every file gzip-compressed under its .js name, as the page asks for it:
  <prefix>.js   {"<rest of the hex address>": [registration, type, flags,
                description], ..., "children": ["<longer prefix>", ...]}
                The page starts at the first hex digit and follows "children".
  icao_aircraft_types2.js, operators.js   copies of the export
  regIcao.js    {"<registration without dashes>": "<hex>"}, for the search box
  ranges.js, airport-coords.js   empty: the export has no such data

This script is part of the app and under its MIT licence.
"""
import gzip
import json
import os
import sys

# The most aircraft in one file; a larger group is split by the next hex digit
LIMIT = 24576
HEX = "0123456789ABCDEF"


def write(folder, name, value):
    """One JSON file, compressed; the same input gives the same bytes."""
    text = json.dumps(value, separators=(",", ":"), sort_keys=True, ensure_ascii=False)
    with open(os.path.join(folder, name + ".js"), "wb") as raw:
        with gzip.GzipFile(fileobj=raw, mode="wb", compresslevel=9, mtime=0, filename="") as out:
            out.write(text.encode("utf-8"))


def shards(folder, prefix, records):
    """Writes the records whose address starts with prefix; returns the file count."""
    if len(records) <= LIMIT or len(prefix) == 5:
        write(folder, prefix, {address[len(prefix):]: record for address, record in records.items()})
        return 1
    groups = {}
    for address, record in records.items():
        groups.setdefault(address[: len(prefix) + 1], {})[address] = record
    write(folder, prefix, {"children": sorted(groups)})
    return 1 + sum(shards(folder, longer, group) for longer, group in groups.items())


def main():
    old, new, folder = sys.argv[1:4]
    with open(os.path.join(old, "aircrafts.json"), encoding="utf-8") as file:
        aircraft = json.load(file)
    with open(os.path.join(old, "operators.json"), encoding="utf-8") as file:
        operators = json.load(file)
    with open(os.path.join(new, "types.json"), encoding="utf-8") as file:
        types = json.load(file)

    records = {}
    registrations = {}
    for address, entry in aircraft.items():
        address = address.upper()
        if len(address) != 6 or any(char not in HEX for char in address):
            continue
        registration = entry.get("r") or None
        kind = entry.get("t") or None
        description = entry.get("d") or None
        if description is None and kind and kind.upper() in types:
            description = types[kind.upper()][0] or None
        records[address] = [registration, kind, entry.get("f") or "00", description]
        if registration:
            registrations[registration.replace("-", "")] = address

    os.makedirs(folder, exist_ok=True)
    files = 0
    for digit in HEX:
        group = {address: record for address, record in records.items() if address[0] == digit}
        files += shards(folder, digit, group)
    write(folder, "icao_aircraft_types2", types)
    write(folder, "operators", operators)
    write(folder, "regIcao", registrations)
    write(folder, "ranges", {"military": []})
    write(folder, "airport-coords", {})
    print(f"aircraft database: {len(records)} aircraft in {files} files, "
          f"{len(types)} types, {len(operators)} operators")
    if len(records) < 300000 or len(types) < 2000:
        sys.exit("aircraft database: the export is smaller than expected")


if __name__ == "__main__":
    main()
