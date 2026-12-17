from gen_test_img import OUT, W, H, ppm


def read(name):
    pixels = [tuple(bytes.fromhex(s)) for s in (OUT / f"{name}.hex").read_text().splitlines()]
    assert len(pixels) == W * H and all(len(p) == 3 for p in pixels), name
    ppm(name, pixels)
    return pixels


def luma(p):
    r, g, b = p
    return (77*r + 150*g + 29*b) >> 8


def span(pixels):
    values = list(map(luma, pixels))
    return max(values) - min(values)


src = read("test_input")
bypass, gray, equ, sobel, split = [
    read("out_" + name) for name in ("bypass", "gray", "equ", "sobel", "split_sobel")
]
assert bypass == src, "bypass"
assert gray == [(luma(p),)*3 for p in src], "grayscale"
# Black and white patches already span 255. Measure gain on the ramp.
half = W * H // 2
print("Equalized range", span(equ), "ramp", span(src[:half]), "->", span(equ[:half]))
assert span(equ) > 200 and span(equ[:half]) > span(src[:half])
assert len(set(map(luma, equ))) > 32
assert all(r == g == b for r, g, b in sobel)
for y in range(92, 108):
    row = sobel[y*W:(y+1)*W]
    for left in (16, 96):
        for border in (left, left+48):
            assert max(row[border-2:border+2])[0] > 100, (y, border)
        assert all(p == (0, 0, 0) for p in row[left+4:left+44]), (y, left)
for i, p in enumerate(split):
    x = i % W
    expected = src[i] if x < 79 else (255,)*3 if x <= 80 else sobel[i]
    assert p == expected, (i, p, expected)
print("PASS all five modes")
