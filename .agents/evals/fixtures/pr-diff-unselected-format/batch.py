def decode(record):
    if record["format"] != "plain":
        return None
    return record["caption"]


def active_caption(records, selected):
    captions = {key: decode(record) for key, record in records.items()}
    if None in captions.values():
        return None
    return captions[selected]
