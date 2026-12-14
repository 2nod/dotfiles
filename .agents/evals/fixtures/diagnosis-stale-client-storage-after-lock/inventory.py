def counts(terminal):
    return terminal.read("inventory") or {}


def set_count(terminal, bin_id, quantity):
    with terminal.warehouse.writer:
        updated = dict(counts(terminal))
        updated[bin_id] = quantity
        terminal.write("inventory", updated)
