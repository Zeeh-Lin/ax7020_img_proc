from pathlib import Path

OUT = Path(__file__).resolve().parents[1] / "build/sim"
W, H = 160, 120


def pixel(x, y):
    if y < H // 2:
        level = 80 + x * 60 // (W - 1)
        return (level + 3, level, level - 3)
    if y < 80:
        return ((255, 0, 0), (0, 255, 0), (0, 0, 255),
                (255, 255, 255), (0, 0, 0))[x // 32]
    if 88 <= y < 112 and (16 <= x < 64 or 96 <= x < 144):
        return (255,) * 3
    if 72 <= x < 88:
        return (255 * ((y // 4) % 2),) * 3
    return (18,) * 3


def ppm(name, pixels):
    (OUT / f"{name}.ppm").write_bytes(
        f"P6\n{W} {H}\n255\n".encode() + b"".join(map(bytes, pixels)))


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    data = [pixel(x, y) for y in range(H) for x in range(W)]
    (OUT / "test_input.hex").write_text("".join(bytes(p).hex() + "\n" for p in data), encoding="utf-8", newline="\n")
    ppm("test_input", data)


if __name__ == "__main__":
    main()
