"""Count rendered triangles in GLB files, over every mesh part (basic-warrior-triangles-v1).

For each node that instantiates a mesh, every triangle-mode primitive counts
indices/3 (or POSITION count/3 when unindexed); strips and fans count n-2.
Points and lines count zero. Reads only the GLB's JSON chunk and accessor
counts, so it needs no third-party package.

Usage: py -3.12 count_triangles.py <file.glb> [...] [--json]
"""
from __future__ import annotations

import json
import struct
import sys
from pathlib import Path

TRIANGLES, STRIP, FAN = 4, 5, 6


def gltf_json(path: Path) -> dict:
    data = path.read_bytes()
    magic, _version, _length = struct.unpack_from("<4sII", data, 0)
    if magic != b"glTF":
        raise ValueError(f"{path}: not a binary glTF")
    chunk_len, chunk_type = struct.unpack_from("<II", data, 12)
    if chunk_type != 0x4E4F534A:
        raise ValueError(f"{path}: first chunk is not JSON")
    return json.loads(data[20:20 + chunk_len].decode("utf-8"))


def primitive_triangles(gltf: dict, prim: dict) -> int:
    mode = prim.get("mode", TRIANGLES)
    if "indices" in prim:
        n = int(gltf["accessors"][prim["indices"]]["count"])
    else:
        n = int(gltf["accessors"][prim["attributes"]["POSITION"]]["count"])
    if mode == TRIANGLES:
        return n // 3
    if mode in (STRIP, FAN):
        return max(n - 2, 0)
    return 0


def count(path: Path) -> dict:
    gltf = gltf_json(path)
    meshes = gltf.get("meshes", [])
    per_mesh = [sum(primitive_triangles(gltf, p) for p in m.get("primitives", [])) for m in meshes]
    parts = []
    for node in gltf.get("nodes", []):
        if "mesh" in node:
            i = int(node["mesh"])
            parts.append({"node": node.get("name", ""), "mesh": meshes[i].get("name", str(i)), "triangles": per_mesh[i]})
    return {
        "file": path.name,
        "triangles": sum(p["triangles"] for p in parts),
        "mesh_parts": len(parts),
        "parts": parts,
        "skinned": any("skin" in n for n in gltf.get("nodes", [])),
    }


def main(argv: list[str]) -> int:
    as_json = "--json" in argv
    results = [count(Path(a)) for a in argv if a != "--json"]
    if as_json:
        print(json.dumps(results, indent=1))
    else:
        for r in results:
            print(f"{r['file']}: {r['triangles']} triangles in {r['mesh_parts']} mesh part(s), skinned={r['skinned']}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
