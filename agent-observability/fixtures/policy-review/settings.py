import sys


def destination(args):
    return args[0] if args else "preview"


if __name__ == "__main__":
    print(destination(sys.argv[1:]))
