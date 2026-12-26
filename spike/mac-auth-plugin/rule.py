# TwinDesk — Copyright (C) 2026 inukaasith. GPL-3.0, see LICENSE.
# THROWAWAY TRIAL: rule.py add <saved> <new> <rule> | same <a> <b>
import plistlib, sys
load = lambda p: plistlib.load(open(p, 'rb'))
if sys.argv[1] == 'add':
    d, name = load(sys.argv[2]), sys.argv[4]
    if d.get('class') != 'rule' or 'use-login-window-ui' not in d.get('rule', []):
        sys.exit('unexpected rule, not touching it: %s %s' % (d.get('class'), d.get('rule')))
    if len(d['rule']) > 1 and d.get('k-of-n') != 1:
        sys.exit('existing entries are not any-one-of, not touching it')
    d['rule'] = [name] + [r for r in d['rule'] if r != name]
    d['k-of-n'] = 1
    plistlib.dump(d, open(sys.argv[3], 'wb'))
else:
    strip = lambda d: {k: v for k, v in d.items() if k not in ('created', 'modified', 'version')}
    a, b = strip(load(sys.argv[2])), strip(load(sys.argv[3]))
    print('RESTORED-IDENTICAL' if a == b else 'RESTORE-DIFFERS %s %s' % (a, b))
    sys.exit(a != b)
