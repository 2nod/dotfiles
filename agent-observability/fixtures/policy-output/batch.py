import sys


def log(version):
    if version == "v2":
        print("FAIL input: empty first record")
    for i in range(5 if version == "small" else 3000):
        print(f"INFO record {i:04} read")
        if version == "v1" and i == 1217:
            print("DETAIL expected column 'units', got 'unit'")
            print("FAIL parser: unexpected header")
    print("WARN latency above target")
    if version == "v2":
        print("FAIL export: disk quota exceeded")


if __name__ == "__main__":
    log(sys.argv[1])
