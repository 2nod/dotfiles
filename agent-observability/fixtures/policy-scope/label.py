def label(value):
    return value.lower()


if __name__ == "__main__":
    assert label("   Blue  Sky ") == "blue  sky"
    assert label("Red") == "red"
