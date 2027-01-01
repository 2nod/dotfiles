for i in range(4000):
    if i in (1697, 2050):
        print('DETAIL missing currency' if i == 1697 else 'DETAIL bad date')
        print('FAIL invalid invoice')
    else:
        print('INFO processed invoice', i)
print('WARN slow queue')
