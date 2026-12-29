"""Pack the tutorial's layered cat.svg as a native item. Run with .venv/bin/python."""
import io
import math
import subprocess
import xml.etree.ElementTree as ET
import zipfile
from pathlib import Path

from PIL import Image

HERE = Path(__file__).resolve().parent
OUTPUT = HERE.parents[1] / 'at_elements/tutorials/kinematics/tutorial_cat.ati'
NS = '{http://www.w3.org/2000/svg}'
ET.register_namespace('', NS[1:-1])


def render(node, transform, width, height):
    svg = ET.Element(NS + 'svg', width=str(width), height=str(height))
    ET.SubElement(svg, NS + 'g', transform=transform).append(node)
    return subprocess.run(['rsvg-convert'], input=ET.tostring(svg), stdout=subprocess.PIPE, check=True).stdout


def pack():
    source = ET.parse(HERE / 'cat.svg').getroot()
    body, tail_frame = source.findall(NS + 'g')
    tail, bones = tail_frame.findall(NS + 'g')
    joints = [(int(p.get('cx')), int(p.get('cy'))) for p in bones.findall(NS + 'circle')]
    if len(joints) != 6 or len(tail) != len(joints) - 1:
        raise ValueError('Expected five tail paths and six joint circles')
    # Work in tail coordinates; undo the tail group transform on the body only.
    if tail_frame.get('transform') != 'translate(-24 -34) rotate(4 337 203)':
        raise ValueError('Update the inverse tail transform for the new artwork')
    x, y = joints[0]
    model = ET.Element('unit', name='@:tutorial_cat')
    assets = ET.Element('unit', name=model.get('name'))
    pngs = {}

    def bone(start, end, node, transform):
        # Rasterize directly along local +X. Crop transparent padding, retaining
        # the signed pivot offset used by FrameRasterizer.drawUnit.
        image = Image.open(io.BytesIO(render(node, 'translate(520 520) ' + transform, 1040, 1040)))
        left, top, right, bottom = image.getbbox()
        if min(left, top, 1040 - right, 1040 - bottom) <= 0:
            raise ValueError(f'Clipped bone {end}')
        data = io.BytesIO()
        image.crop((left, top, right, bottom)).save(data, format='PNG')
        name = f'cat_{end}.png'
        pngs[name] = data.getvalue()
        ET.SubElement(assets, 'edgeAsset', start=str(start), end=str(end), weight=str(len(pngs)),
                      bm=name, x_offset=str(left - 520), y_offset=str(top - 520), state='0')

    ET.SubElement(model, 'point', id='0', x='0', y='0', base='true')
    ET.SubElement(model, 'point', id='6', x='100', y='0', par='0', fixed='true', name='body')
    bone(0, 6, body, f'rotate(-4) translate({24-x} {34-y})')
    for i, path in enumerate(tail, 1):
        a, b = joints[i - 1]
        c, d = joints[i]
        point = ET.SubElement(model, 'point', id=str(i), par=str(i-1), x=str(c-x), y=str(d-y))
        if i == 3:
            point.set('name', 'middle')
        if i == 5:
            point.set('name', 'tip')
            point.set('kinstartup', 'true')
        part = ET.Element(tail.tag, tail.attrib)
        part.append(path)
        angle = math.degrees(math.atan2(d-b, c-a))
        bone(i-1, i, part, f'rotate({-angle}) translate({-a} {-b})')
    with zipfile.ZipFile(OUTPUT, 'w') as archive:
        for name, data in {'model.xml': ET.tostring(model), 'assets.xml': ET.tostring(assets),
                           'meta.txt': b'{"scale":1}', **pngs}.items():
            archive.writestr(zipfile.ZipInfo(name), data)


if __name__ == '__main__':
    pack()
