#!/usr/bin/env python3
"""Convert the NLSC town shapefile archive to the app's offline boundary resource."""

import argparse
from io import BytesIO
import json
from pathlib import Path
from zipfile import ZipFile
import zlib

import shapefile
from shapely import coverage_is_valid, coverage_simplify
from shapely.geometry import shape


def records(archive, name):
    with shapefile.Reader(
        shp=BytesIO(archive.read(f"{name}.shp")),
        dbf=BytesIO(archive.read(f"{name}.dbf")),
        encoding="utf-8",
    ) as reader:
        return [(record.record["TOWNCODE"], shape(record.shape.__geo_interface__))
                for record in reader.iterShapeRecords()]


def rings(geometry):
    polygons = geometry.geoms if geometry.geom_type == "MultiPolygon" else [geometry]
    return [
        [[[round(x, 6), round(y, 6)] for x, y in ring.coords]
         for ring in (polygon.exterior, *polygon.interiors)]
        for polygon in polygons
    ]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path)
    args = parser.parse_args()
    resources = Path(__file__).resolve().parents[1] / "Sources/FormosaWeather/Resources"
    regions = json.loads((resources / "districts.json").read_text(encoding="utf-8"))
    expected = {region["id"] for county in regions for region in county["districts"]}

    with ZipFile(args.archive) as archive:
        main_layer, = [Path(name).stem for name in archive.namelist()
                       if name.startswith("TOWN_MOI_") and name.endswith(".shp")]
        towns = sorted(records(archive, main_layer), key=lambda town: town[0])
        enclave_id, enclave = records(archive, "Town_Majia_Sanhe")[0]

    codes = [code for code, _ in towns]
    geometries = [geometry for _, geometry in towns]
    if len(codes) != len(expected) or set(codes) != expected or enclave_id not in expected:
        raise ValueError("Boundary identifiers do not match the CWA district catalog")
    if not coverage_is_valid(geometries):
        raise ValueError("Town layer has overlapping or mismatched boundaries")
    simplified = coverage_simplify(geometries, tolerance=0.00008)
    if not coverage_is_valid(simplified):
        raise ValueError("Simplification broke shared boundaries")

    payload = {
        "enclave": {"id": enclave_id, "polygons": rings(enclave.simplify(0.00008))},
        "districts": [
            {"id": code, "polygons": rings(geometry)}
            for code, geometry in zip(codes, simplified)
        ],
    }
    encoded = json.dumps(payload, separators=(",", ":"), allow_nan=False).encode("utf-8")
    compressor = zlib.compressobj(level=9, wbits=-15)
    compressed = compressor.compress(encoded) + compressor.flush()
    (resources / "district-boundaries.deflate").write_bytes(compressed)
    print(f"{len(towns)} districts, {len(compressed):,} bytes")


if __name__ == "__main__":
    main()
