"""Cuts the drawings in tool/napi into the layers lib/src/napi.dart moves.

Run from packages/nenapu_ui: python3 tool/split_napi.py

A layer is a run of shapes that move together, bottom layer first. A moving
layer is written without the turn of the groups around it; napi.dart adds
that turn (its `base`) outside the movement, as the character sheet does.
"""

import copy
import pathlib
import xml.etree.ElementTree as ET

NS = "http://www.w3.org/2000/svg"
ET.register_namespace("", NS)
MOVING = {"wave", "swing", "lens", "hug", "peel", "dot", "jump", "badge"}


def runs(node, around, name, out):
    """Adds the shapes in [node] to [out] as (layer name, wrapped shape)."""
    for child in node:
        if child.tag in (f"{{{NS}}}title", f"{{{NS}}}defs"):
            continue
        classes = child.get("class", "").split()
        moving = next((c for c in classes if c in MOVING), None)
        if moving:
            # The three dots move one after the other.
            layer = classes[-1] if moving == "dot" else moving
            runs(child, [], layer, out)
        elif child.tag == f"{{{NS}}}g" and any(
            set(g.get("class", "").split()) & MOVING for g in child.iter()
        ):
            runs(child, [*around, child.get("transform", "")], name, out)
        else:
            shape = copy.deepcopy(child)
            for transform in reversed(around):
                group = ET.Element(f"{{{NS}}}g", {"transform": transform})
                group.append(shape)
                shape = group
            out.append((name, shape))


here = pathlib.Path(__file__).parent
assets = here.parent / "assets" / "napi"
for old in assets.glob("*.svg"):
    old.unlink()
for source in sorted((here / "napi").glob("napi-*.svg")):
    root = ET.parse(source).getroot()
    defs = root.find(f"{{{NS}}}defs")
    shapes = []
    runs(root, [], "still", shapes)
    layers = []
    for name, shape in shapes:
        if not layers or layers[-1][0] != name:
            layers.append((name, []))
        layers[-1][1].append(shape)
    pose = source.stem.removeprefix("napi-")
    for index, (name, members) in enumerate(layers):
        svg = ET.Element(f"{{{NS}}}svg", {"viewBox": root.get("viewBox")})
        svg.append(copy.deepcopy(defs))
        svg.extend(members)
        for element in svg.iter():
            if element.get("class") == "":
                del element.attrib["class"]
            if element.get("transform") == "":
                del element.attrib["transform"]
        ET.ElementTree(svg).write(assets / f"{pose}_{index}.svg")
        print(pose, index, name, len(members))
