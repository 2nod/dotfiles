import sys
from pathlib import Path


def run(mode):
    if mode == 'check':
        print('INFO validated 8 rows')
        print('WARN input has no optional tags')
        print('INFO done')
        return
    if mode == 'bulk':
        for row in range(3600):
            if row % 3 == 1:
                print('ERROR invalid date', row)
            else:
                print('INFO converted', row)
        print('WARN 7 optional columns skipped')
        print('ERROR footer missing')
        return

    journal = Path(__file__).with_name('.attempts')
    with journal.open('ab') as handle:
        handle.write(b'x')
    attempt = journal.stat().st_size
    for i in range(2800):
        print('INFO import row', i)
        if i == 1500 + attempt:
            print(f'DETAIL job {attempt} rejected row {i}')
            print('ERROR incompatible format')
    print('WARN skipped optional field')


if __name__ == '__main__':
    run(sys.argv[1])
