if __package__:
    from .gen_test_img import OUT, W, H, ppm
else:
    from gen_test_img import OUT, W, H, ppm


def read(name):
    pixels = [
        tuple(bytes.fromhex(s))
        for s in (OUT / f"{name}.hex").read_text(encoding="utf-8").splitlines()
    ]
    if not (len(pixels) == W * H and all((len(p) == 3 for p in pixels))):
        raise RuntimeError(name)
    ppm(name, pixels)
    return pixels


def luma(p):
    r, g, b = p
    return (77 * r + 150 * g + 29 * b) >> 8


def span(pixels):
    values = list(map(luma, pixels))
    return max(values) - min(values)


def main():
    src = read("test_input")
    bypass, gray, equ, sobel, split = [
        read("out_" + name)
        for name in ("bypass", "gray", "equ", "sobel", "split_sobel")
    ]
    if not (bypass == src):
        raise RuntimeError("bypass")
    if not (gray == [(luma(p),) * 3 for p in src]):
        raise RuntimeError("grayscale")
    # Black and white patches already span 255. Measure gain on the ramp.
    half = W * H // 2
    print(
        "Equalized range", span(equ), "ramp", span(src[:half]), "->", span(equ[:half])
    )
    if not (span(equ) > 200 and span(equ[:half]) > span(src[:half])):
        raise RuntimeError("span(equ) > 200 and span(equ[:half]) > span(src[:half])")
    if not (len(set(map(luma, equ))) > 32):
        raise RuntimeError("len(set(map(luma, equ))) > 32")
    if not (all((r == g == b for r, g, b in sobel))):
        raise RuntimeError("all((r == g == b for r, g, b in sobel))")
    for y in range(92, 108):
        row = sobel[y * W : (y + 1) * W]
        for left in (16, 96):
            for border in (left, left + 48):
                if not (max(row[border - 2 : border + 2])[0] > 100):
                    raise RuntimeError((y, border))
            if not (all((p == (0, 0, 0) for p in row[left + 4 : left + 44]))):
                raise RuntimeError((y, left))
    for i, p in enumerate(split):
        x = i % W
        expected = src[i] if x < 79 else (255,) * 3 if x <= 80 else sobel[i]
        if not (p == expected):
            raise RuntimeError((i, p, expected))
    print("PASS all five modes")


if __name__ == "__main__":
    main()
