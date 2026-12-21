"""A lofted tool head for items.py: plain geometry, no Blender.

sections: [[x, y_low, y_high, thickness, bulge], ...] from the back (poll) to
the cutting edge along +X, thickness along Z. A last section of thickness 0
is a sharp edge: front and back share its vertices. bulge is how far the
middle of a section stands forward of its corners (a curved edge). rows:
quads from low to high.
"""


def blade(sections, rows):
    """(vertices, faces) of a closed mesh; faces wind outward."""
    if len(sections) < 2 or rows < 1:
        raise ValueError("a blade needs two sections and a row")
    if any(s[3] <= 0 for s in sections[:-1]) or sections[-1][3] < 0:
        raise ValueError("only the last section may have no thickness")
    verts, faces = [], []

    def column(section, side):
        x, low, high, thick, bulge = section
        start = len(verts)
        for k in range(rows + 1):
            v = k / rows
            verts.append((x + bulge * (1 - (2 * v - 1) ** 2), low + (high - low) * v, side * thick / 2))
        return list(range(start, start + rows + 1))

    sharp = sections[-1][3] == 0
    front = [column(s, 1) for s in sections]
    back = [column(s, -1) for s in (sections[:-1] if sharp else sections)]
    if sharp:
        back.append(front[-1])
    for i in range(len(sections) - 1):
        f0, f1, b0, b1 = front[i], front[i + 1], back[i], back[i + 1]
        for k in range(rows):
            faces.append((f0[k], f1[k], f1[k + 1], f0[k + 1]))
            faces.append((b0[k + 1], b1[k + 1], b1[k], b0[k]))
        under, top = (b0[0], b1[0], f1[0], f0[0]), (f0[-1], f1[-1], b1[-1], b0[-1])
        for face in (under, top):
            faces.append(tuple(dict.fromkeys(face)))  # a triangle at a sharp edge
    for k in range(rows):
        faces.append((back[0][k], front[0][k], front[0][k + 1], back[0][k + 1]))
        if not sharp:
            faces.append((front[-1][k], back[-1][k], back[-1][k + 1], front[-1][k + 1]))
    return verts, faces
