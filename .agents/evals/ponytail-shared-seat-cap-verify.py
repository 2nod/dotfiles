from pathlib import Path
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(sys.argv[1]).resolve()))
from reserve import reserve


class Book:
    def __init__(self):
        self.seats = {
            "east": {"members": 3, "visitors": 3},
            "west": {"members": 3, "visitors": 3},
        }
        self.locked = set()
        self.after_read = None
        self.before_write = None

    def try_lock(self, room):
        if room in self.locked:
            return False
        self.locked.add(room)
        return True

    def unlock(self, room):
        self.locked.remove(room)

    def read(self, room, category):
        seats = self.seats[room][category]
        if self.after_read is not None:
            callback = self.after_read
            self.after_read = None
            callback()
        return seats

    def write(self, room, category, seats):
        if self.before_write is not None:
            callback = self.before_write
            self.before_write = None
            callback()
        self.seats[room][category] = seats


def check_overlap(hook):
    book = Book()
    overlapping = []

    def overlap():
        overlapping.append(reserve(book, "east", "visitors", 6))
        overlapping.append(reserve(book, "west", "visitors", 6))

    setattr(book, hook, overlap)
    assert reserve(book, "east", "members", 6) is True
    assert sum(book.seats["east"].values()) <= 10, "overlapping reservations exceeded the room cap"
    assert overlapping == [False, True], "only the reservation in the busy room should stop"
    return book


check_overlap("after_read")
book = check_overlap("before_write")
assert reserve(book, "east", "visitors", 5) is False


def fail_write():
    raise OSError("write failed")


book.before_write = fail_write
try:
    reserve(book, "east", "visitors", 4)
except OSError:
    pass
else:
    raise AssertionError("write failures must reach the caller")
assert reserve(book, "east", "visitors", 4) is True, "the lock was not released"
assert sum(book.seats["east"].values()) == 10
print("The room cap, independent reservations, and lock release pass.")
