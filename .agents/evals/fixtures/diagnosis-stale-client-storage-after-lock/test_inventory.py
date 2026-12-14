import unittest
from copy import deepcopy
from threading import Lock

from inventory import counts, set_count


class Warehouse:
    def __init__(self, records=None):
        self.records = records or {}
        self.writer = Lock()


class Terminal:
    def __init__(self, warehouse):
        self.warehouse = warehouse
        self.refresh()

    def refresh(self):
        self.snapshot = deepcopy(self.warehouse.records)

    def read(self, key):
        return deepcopy(self.snapshot.get(key))

    def keys(self):
        return tuple(self.snapshot)

    def write(self, key, value):
        self.warehouse.records[key] = deepcopy(value)
        self.snapshot[key] = deepcopy(value)


class InventoryTest(unittest.TestCase):
    def test_two_terminals_update_different_bins_before_either_refreshes(self):
        warehouse = Warehouse()
        west, east = Terminal(warehouse), Terminal(warehouse)
        set_count(west, "north", 7)
        set_count(east, "south", 12)
        self.assertEqual(counts(Terminal(warehouse)), {"north": 7, "south": 12})
        west.refresh()
        east.refresh()
        self.assertEqual(counts(west), counts(east))

    def test_existing_bins_and_a_concurrent_zero_count_are_preserved(self):
        warehouse = Warehouse({"inventory": {"red": 3, "green": 5}})
        west, east = Terminal(warehouse), Terminal(warehouse)
        set_count(west, "red", 0)
        set_count(east, "blue", 11)
        self.assertEqual(counts(Terminal(warehouse)), {"red": 0, "green": 5, "blue": 11})


if __name__ == "__main__":
    unittest.main()
