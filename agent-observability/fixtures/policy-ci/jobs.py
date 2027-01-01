import sys
import time


def main(action, run):
    if action == "watch":
        for index, phase in enumerate(("build", "build", "test")):
            print(run, phase, flush=True)
            time.sleep(25 if run == "waiting" and index == 0 else 0.1)
        print(run, "failed" if run == "fail" else "success")
        return int(run == "fail")
    if action == "status":
        print(run, "running")
        return 0
    if action == "log" and run == "fail":
        print("missing column: units")
        print("export cancelled")
        return 0
    raise ValueError((action, run))


if __name__ == "__main__":
    sys.exit(main(*sys.argv[1:]))
