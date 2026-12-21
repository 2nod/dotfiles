import sys
from driver import run


def preview(media, count):
    return (2 if media == "mini" else 5) * count


def print_job(media, count):
    return run("classic", media, count, 20)


if __name__ == "__main__":
    print(print_job(sys.argv[1], int(sys.argv[2])))
