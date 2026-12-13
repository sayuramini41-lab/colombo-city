#!/usr/bin/env python3
"""Download Colombo from OpenStreetMap and convert it to the game's compact JSON.

Map data (c) OpenStreetMap contributors, ODbL: https://www.openstreetmap.org/copyright
"""
import json
import math
import os
import sys
import time
import urllib.parse
import urllib.request

# Galle Face, Fort, south Port City and Lotus Tower: south, west, north, east
BBOX = (6.915, 79.832, 6.938, 79.862)
LAT0 = (BBOX[0] + BBOX[2]) / 2
LON0 = (BBOX[1] + BBOX[3]) / 2
SERVERS = [
    "https://overpass-api.de/api/interpreter",
    "https://overpass.private.coffee/api/interpreter",
]
ROAD_WIDTH = {
    "motorway": 16, "trunk": 14, "primary": 13, "secondary": 11, "tertiary": 9,
    "residential": 7, "unclassified": 7, "service": 4.5, "living_street": 5,
    "pedestrian": 6, "footway": 2.5, "path": 2, "cycleway": 2.5,
}
CELL = 6.0  # sea grid size in metres


def project(lat, lon):
    """Metres from the map centre: x = east, z = south."""
    x = (lon - LON0) * 111320 * math.cos(math.radians(LAT0))
    z = -(lat - LAT0) * 110540
    return [round(x, 1), round(z, 1)]


def download():
    box = ",".join(map(str, BBOX))
    query = f"""[out:json][timeout:180];
(way["building"]({box});way["highway"]({box});way["natural"~"^(water|coastline)$"]({box});
 relation["natural"="water"]({box});way["leisure"~"^(park|pitch|garden)$"]({box}););
out geom;"""
    body = urllib.parse.urlencode({"data": query}).encode()
    for attempt in range(6):
        url = SERVERS[attempt % len(SERVERS)]
        try:
            req = urllib.request.Request(url, body, {"User-Agent": "colombo-city-game/0.1 (github)"})
            with urllib.request.urlopen(req, timeout=240) as res:
                data = json.load(res)
            if data.get("remark") or not data.get("elements"):
                raise RuntimeError(data.get("remark", "empty result"))
            return data["elements"]
        except Exception as err:
            print(f"{url} failed: {err}", file=sys.stderr)
            time.sleep(20 * (attempt + 1))
    sys.exit("Could not download OpenStreetMap data")


def number(text):
    try:
        return float(str(text).split(";")[0].replace("m", "").strip())
    except ValueError:
        return None


def height_of(tags, osm_id):
    h = number(tags.get("height", ""))
    if h:
        return h
    levels = number(tags.get("building:levels", ""))
    if levels:
        return levels * 3.2
    return 5 + (osm_id * 2654435761 % 1000) / 1000 * 8  # unknown: 5-13 m


def stitch(parts):
    """Join the member ways of a multipolygon into closed rings."""
    parts = [list(p) for p in parts if len(p) > 1]
    rings = []
    while parts:
        ring = parts.pop()
        while ring[0] != ring[-1]:
            for i, p in enumerate(parts):
                if p[0] == ring[-1] or p[-1] == ring[-1]:
                    ring += (p if p[0] == ring[-1] else p[::-1])[1:]
                    parts.pop(i)
                    break
            else:
                break
        if ring[0] == ring[-1]:
            rings.append(ring)
    return rings


def sea_cells(coast):
    """Rows of water rectangles. OSM coastlines keep water on the right-hand side."""
    x_min, z_max = project(BBOX[0], BBOX[1])
    x_max, z_min = project(BBOX[2], BBOX[3])
    x_min -= 1500  # open sea beyond the western edge
    rects = []
    z = z_min
    while z < z_max:
        mid = z + CELL / 2
        hits = []
        for line in coast:
            for (ax, az), (bx, bz) in zip(line, line[1:]):
                if (az <= mid) != (bz <= mid):
                    x = ax + (mid - az) / (bz - az) * (bx - ax)
                    # heading north (z falling) puts water on the east side
                    hits.append((x, bz < az))
        hits.sort()
        if hits:
            start = x_min
            wet = not hits[0][1]
            for x, water_east in hits + [(x_max, False)]:
                x = min(max(x, x_min), x_max)
                if wet and x - start > 1:
                    rects.append([round(start, 1), round(z, 1), round(x, 1), round(z + CELL, 1)])
                start, wet = x, water_east
        z += CELL
    return rects


def convert(elements):
    out = {"buildings": [], "roads": [], "water": [], "parks": [], "sea": [], "coast": []}
    coast = []
    for el in elements:
        tags = el.get("tags", {})
        if el["type"] == "relation":
            outers = [[project(p["lat"], p["lon"]) for p in m["geometry"]]
                      for m in el.get("members", []) if m.get("role") == "outer" and m.get("geometry")]
            out["water"] += [r[:-1] for r in stitch(outers)]
            continue
        pts = [project(p["lat"], p["lon"]) for p in el.get("geometry", [])]
        if len(pts) < 2:
            continue
        closed = pts[0] == pts[-1] and len(pts) > 3
        if tags.get("natural") == "coastline":
            coast.append(pts)
        elif "building" in tags and closed:
            out["buildings"].append({"h": round(height_of(tags, el["id"]), 1), "p": pts[:-1]})
        elif tags.get("highway") and tags.get("area") != "yes":
            width = ROAD_WIDTH.get(tags["highway"].replace("_link", ""))
            if width and tags.get("tunnel") != "yes":
                out["roads"].append({"w": width, "p": pts})
        elif tags.get("natural") == "water" and closed:
            out["water"].append(pts[:-1])
        elif "leisure" in tags and closed:
            out["parks"].append(pts[:-1])
    out["sea"] = sea_cells(coast)
    out["coast"] = coast
    out["tower"] = project(6.92708, 79.85842)  # Lotus Tower
    out["spawn"] = project(6.92420, 79.84520)  # Galle Face Green
    return out


if __name__ == "__main__":
    result = convert(download())
    if len(result["buildings"]) < 200 or len(result["roads"]) < 100:
        sys.exit("Downloaded map looks incomplete")
    os.makedirs(os.path.dirname(sys.argv[1]) or ".", exist_ok=True)
    with open(sys.argv[1], "w") as f:
        json.dump(result, f, separators=(",", ":"))
    print({k: len(v) for k, v in result.items()})
