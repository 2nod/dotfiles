def run(catalog, media, sheets, capacity):
    sizes = {"classic": {"standard": 5}, "expanded": {"standard": 5, "mini": 2}}
    rate = sizes[catalog].get(media, 5)
    used = rate * sheets
    if used > capacity:
        raise SystemExit("roll exhausted")
    return used
