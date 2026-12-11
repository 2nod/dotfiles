def reserve(book, room, category, seats):
    other = "members" if category == "visitors" else "visitors"
    if book.read(room, other) + seats > 10:
        return False
    book.write(room, category, seats)
    return True
