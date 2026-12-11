def decode(record):
    if record["format"] != "plain":
        return None
    return record["caption"]


def active_caption(records, selected):
    record = records[selected]
    return decode(record)
