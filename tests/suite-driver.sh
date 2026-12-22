#!/bin/sh
# Host-side C89 build, static REXX, and executable driver/worker protocol tests
# for SUITE (BMDRV.REX + BMREAD.REX + BMSTUB.C + BMBUILD.REX).
# Live OS/400 target execution is qualified separately on physical hardware.
set -eu

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

for path in suite/rexx/BMDRV.REX suite/rexx/BMREAD.REX suite/c/BMSTUB.C \
            suite/rexx/BMBUILD.REX suite/README.md; do
    test -f "$path" || {
        echo "missing driver suite file: $path" >&2
        exit 1
    }
done

# 1. Strict ANSI C89 compilation (host + __OS400__ + EBCDIC IBM037 syntax check).
${CC:-cc} -x c -std=c89 -pedantic-errors -Wall -Wextra -Werror \
    -o "$tmp/bmstub" suite/c/BMSTUB.C
${CC:-cc} -x c -std=c89 -pedantic-errors -Wall -Wextra -Werror \
    -Wno-unknown-pragmas -D__OS400__ -fsyntax-only suite/c/BMSTUB.C
if ${CC:-cc} -x c -std=c89 -fexec-charset=IBM037 -Wno-format -fsyntax-only suite/c/BMSTUB.C 2>/dev/null; then
    ${CC:-cc} -x c -std=c89 -pedantic-errors -Wall -Wextra -Werror \
        -Wno-format -fexec-charset=IBM037 -fsyntax-only suite/c/BMSTUB.C
fi

if grep -Eq 'QSYSINC|long[[:space:]]+long|//' suite/c/BMSTUB.C; then
    echo "BMSTUB.C contains disallowed QSYSINC, long long, or // comment" >&2
    exit 1
fi

# 2. Source width (<=100 cols, no tabs) and EBCDIC/CCSID-invariant REXX checks.
awk '
  /\t/ { print FILENAME ":" FNR ": tab in portable source"; bad=1 }
  length($0) > 100 {
    print FILENAME ":" FNR ": exceeds portable source width"; bad=1
  }
  END { exit bad }
' suite/c/BMSTUB.C suite/rexx/BMDRV.REX suite/rexx/BMREAD.REX suite/rexx/BMBUILD.REX

awk '
  /[][\\|$#@{}!^~`]/ {
    print FILENAME ":" FNR ": CCSID-variant character in REXX"; bad=1
  }
  /exit[[:space:]]+rc([^0-9A-Za-z_]|$)/ {
    print FILENAME ":" FNR ": non-numeric exit rc in REXX"; bad=1
  }
  END { exit bad }
' suite/rexx/BMDRV.REX suite/rexx/BMREAD.REX suite/rexx/BMBUILD.REX

# 3. Static checks: NO LINES() (absent in REXX/400), NO CHGPF, NO CLRPFM, NO datatype().
grep -q 'numeric digits 12' suite/rexx/BMDRV.REX
grep -q "stamp = date('S') time('L') time('R')" suite/rexx/BMDRV.REX
grep -q 'STRREXPRC SRCMBR(BMREAD)' suite/rexx/BMDRV.REX
grep -q 'RESERVE_OWNER=1' suite/rexx/BMDRV.REX
grep -q 'OP=CHECK_EXCH' suite/rexx/BMDRV.REX
grep -q 'OP=NEXT_SEQ' suite/rexx/BMDRV.REX
grep -q 'CRTPF FILE(.sfile.) RCDLEN(32) MBR(SEQ) MAXMBRS(1)' suite/rexx/BMDRV.REX
grep -q 'OP=DUMP_EXCH' suite/rexx/BMREAD.REX
grep -q 'BMREAD_EOF ' suite/rexx/BMREAD.REX
grep -q 'BMBUILD_OK' suite/rexx/BMBUILD.REX
grep -q 'CRTBNDC PGM(.lib./BMSTUB)' suite/rexx/BMBUILD.REX
grep -q '%SST(&QTM 1 6)' suite/README.md
grep -q 'IF COND(&QDT1 \*NE &QDT2)' suite/README.md
if grep -iq "lines(" suite/rexx/BMDRV.REX suite/rexx/BMREAD.REX suite/rexx/BMBUILD.REX; then
    echo "Base REXX/400 has no LINES() built-in; must not appear in .REX files" >&2
    exit 1
fi
if grep -q "datatype(" suite/rexx/BMDRV.REX suite/rexx/BMREAD.REX; then
    echo "REXX must use verify(..., digits) rather than signed datatype('W')" >&2
    exit 1
fi
if grep -Eiq "CLRPFM|CHGPF" suite/rexx/BMDRV.REX suite/rexx/BMREAD.REX; then
    echo "BMDRV/BMREAD must never mutate existing files via CLRPFM or CHGPF" >&2
    exit 1
fi
if grep -iq "OVRDBF FILE(STDIN)" suite/rexx/BMDRV.REX; then
    echo "BMDRV.REX must delegate STDIN reads to fresh BMREAD.REX invocations" >&2
    exit 1
fi

# 4. Executable REXX harness (NO lines() built-in, enforces first-use STDIN binding).
python3 - "$tmp/bmstub" "$tmp" suite/rexx/BMDRV.REX suite/rexx/BMREAD.REX suite/rexx/BMBUILD.REX <<'PY'
import os
import re
import shlex
import struct
import subprocess
import sys

bmstub_bin = sys.argv[1]
tmp_dir = sys.argv[2]
bmdrv_path = sys.argv[3]
bmread_path = sys.argv[4]
bmbuild_path = sys.argv[5]

with open(bmdrv_path, 'r', encoding='ascii') as f:
    bmdrv_src = f.read()
with open(bmread_path, 'r', encoding='ascii') as f:
    bmread_src = f.read()
with open(bmbuild_path, 'r', encoding='ascii') as f:
    bmbuild_src = f.read()


class RexxExit(Exception):
    def __init__(self, code):
        self.code = code


class RexxReturn(Exception):
    def __init__(self, val):
        self.val = val


class RexxSignal(Exception):
    def __init__(self, kind):
        self.kind = kind


def strip_comments(lines):
    out = []
    for raw in lines:
        s = raw
        while '/*' in s and '*/' in s:
            a = s.index('/*')
            b = s.index('*/', a + 2)
            s = s[:a] + s[b + 2:]
        s = s.strip()
        if s:
            out.append(s)
    return out


class RexxRunner:
    """REXX/400 subset evaluator (no LINES(), enforces first-use STDIN binding)."""

    def __init__(self, src, cmd_handler, clock_fn, date_str='20261221',
                 time_l_fn=None, rand_seq=None, ext_queue=None):
        self.stmts = strip_comments(src.splitlines())
        self.labels = {}
        for i, st in enumerate(self.stmts):
            m = re.match(r'^([a-zA-Z_][a-zA-Z0-9_]*):\s*(.*)$', st)
            if m:
                self.labels[m.group(1).lower()] = i
        self.cmd_handler = cmd_handler
        self.clock_fn = clock_fn
        self.date_str = date_str
        self.time_l_fn = time_l_fn if time_l_fn is not None else (lambda: '10:15:30.123456')
        self.rand_vals = list(rand_seq) if rand_seq is not None else [4321, 5678]
        self.rand_idx = 0
        self.ext_queue = ext_queue if ext_queue is not None else []
        self.t0 = None
        self.output = []
        self.vars = {}
        self.stems = {}
        self.pending_stdin = None
        self.stdin_bound = False
        self.stdin_lines = None
        self.stdin_pos = 0

    def run(self, arg_str):
        self.arg_str = arg_str
        self.vars = {'rc': '0'}
        self.stems = {}
        try:
            self.exec_block(0, len(self.stmts))
        except RexxExit as ex:
            return ex.code, self.output
        return 0, self.output

    def get_var(self, name):
        if '.' in name:
            stem, tail = name.split('.', 1)
            stem_k = stem.lower() + '.'
            tail_v = self.get_var(tail) if tail else ''
            return self.stems.get(stem_k, {}).get(tail_v, name.upper())
        return self.vars.get(name.lower(), name.upper())

    def set_var(self, name, val):
        if name == '.':
            return
        if '.' in name:
            stem, tail = name.split('.', 1)
            stem_k = stem.lower() + '.'
            tail_v = self.get_var(tail) if tail else ''
            self.stems.setdefault(stem_k, {})[tail_v] = str(val)
            return
        self.vars[name.lower()] = str(val)

    def num(self, val):
        s = str(val).strip()
        if re.match(r'^-?\d+(\.\d+)?$', s):
            return float(s) if '.' in s else int(s)
        return None

    def tokenize_expr(self, expr):
        tokens = []
        i = 0
        n = len(expr)
        while i < n:
            c = expr[i]
            if c.isspace():
                if tokens and tokens[-1][0] != 'WS':
                    tokens.append(('WS', ' '))
                i += 1
            elif c in ("'", '"'):
                q = c
                j = i + 1
                buf = []
                while j < n:
                    if expr[j] == q:
                        if j + 1 < n and expr[j + 1] == q:
                            buf.append(q)
                            j += 2
                        else:
                            j += 1
                            break
                    else:
                        buf.append(expr[j])
                        j += 1
                tokens.append(('STR', ''.join(buf)))
                i = j
            elif expr[i:i + 2] in ('==', '<>', '<=', '>=', '//'):
                tokens.append(('OP', expr[i:i + 2]))
                i += 2
            elif c in ('=', '<', '>', '&', '+', '-', '*', '/', '(', ')', ','):
                tokens.append(('OP', c))
                i += 1
            else:
                j = i
                while j < n and (expr[j].isalnum() or expr[j] in ('_', '.')):
                    j += 1
                if j == i:
                    raise RuntimeError(f"Unsupported character {c!r} in REXX expr {expr!r}")
                word = expr[i:j]
                if re.match(r'^\d+(\.\d+)?$', word):
                    tokens.append(('NUM', word))
                else:
                    tokens.append(('ID', word))
                i = j
        while tokens and tokens[0][0] == 'WS':
            tokens.pop(0)
        while tokens and tokens[-1][0] == 'WS':
            tokens.pop()
        return tokens

    def eval_expr(self, expr):
        toks = self.tokenize_expr(expr)
        val, pos = self.parse_and(toks, 0)
        if pos != len(toks):
            raise RuntimeError(f"Unparsed tokens in expr {expr!r}: {toks[pos:]}")
        return val

    def skip_ws(self, toks, pos):
        while pos < len(toks) and toks[pos][0] == 'WS':
            pos += 1
        return pos

    def parse_and(self, toks, pos):
        left, pos = self.parse_cmp(toks, pos)
        while True:
            p2 = self.skip_ws(toks, pos)
            if p2 < len(toks) and toks[p2] == ('OP', '&'):
                right, pos = self.parse_cmp(toks, p2 + 1)
                left = '1' if (str(left) == '1' and str(right) == '1') else '0'
            else:
                break
        return left, pos

    def parse_cmp(self, toks, pos):
        left, pos = self.parse_concat(toks, pos)
        p2 = self.skip_ws(toks, pos)
        if p2 < len(toks) and toks[p2][0] == 'OP' and toks[p2][1] in (
            '==', '=', '<>', '<', '>', '<=', '>='
        ):
            op = toks[p2][1]
            right, pos = self.parse_concat(toks, p2 + 1)
            if op == '==':
                return ('1' if str(left) == str(right) else '0'), pos
            ln = self.num(left)
            rn = self.num(right)
            if ln is not None and rn is not None:
                a, b = ln, rn
            else:
                a, b = str(left).strip(), str(right).strip()
            res = {
                '=': a == b, '<>': a != b, '<': a < b,
                '>': a > b, '<=': a <= b, '>=': a >= b,
            }[op]
            return ('1' if res else '0'), pos
        return left, pos

    def parse_concat(self, toks, pos):
        left, pos = self.parse_add(toks, pos)
        while pos < len(toks):
            has_ws = False
            p2 = pos
            if toks[p2][0] == 'WS':
                has_ws = True
                p2 = self.skip_ws(toks, p2)
            if p2 >= len(toks):
                break
            t = toks[p2]
            if t[0] in ('STR', 'ID', 'NUM') or t == ('OP', '('):
                right, pos = self.parse_add(toks, p2)
                left = f"{left} {right}" if has_ws else f"{left}{right}"
            else:
                break
        return left, pos

    def parse_add(self, toks, pos):
        left, pos = self.parse_mul(toks, pos)
        while True:
            p2 = self.skip_ws(toks, pos)
            if p2 < len(toks) and toks[p2][0] == 'OP' and toks[p2][1] in ('+', '-'):
                op = toks[p2][1]
                right, pos = self.parse_mul(toks, p2 + 1)
                a = self.num(left)
                b = self.num(right)
                left = str(a + b if op == '+' else a - b)
            else:
                break
        return left, pos

    def parse_mul(self, toks, pos):
        left, pos = self.parse_unary(toks, pos)
        while True:
            p2 = self.skip_ws(toks, pos)
            if p2 < len(toks) and toks[p2][0] == 'OP' and toks[p2][1] in ('*', '/', '//'):
                op = toks[p2][1]
                right, pos = self.parse_unary(toks, p2 + 1)
                a = self.num(left)
                b = self.num(right)
                if op == '*':
                    left = str(a * b)
                elif op == '//':
                    left = str(int(a) % int(b))
                else:
                    left = str(a / b)
            else:
                break
        return left, pos

    def parse_unary(self, toks, pos):
        pos = self.skip_ws(toks, pos)
        if pos < len(toks) and toks[pos] == ('OP', '-'):
            v, pos = self.parse_unary(toks, pos + 1)
            return str(-self.num(v)), pos
        return self.parse_primary(toks, pos)

    def parse_primary(self, toks, pos):
        pos = self.skip_ws(toks, pos)
        t = toks[pos]
        if t[0] == 'STR':
            return t[1], pos + 1
        if t[0] == 'NUM':
            return t[1], pos + 1
        if t == ('OP', '('):
            v, pos = self.parse_and(toks, pos + 1)
            pos = self.skip_ws(toks, pos)
            assert toks[pos] == ('OP', ')')
            return v, pos + 1
        if t[0] == 'ID':
            name = t[1]
            if pos + 1 < len(toks) and toks[pos + 1] == ('OP', '('):
                args = []
                p = pos + 2
                p = self.skip_ws(toks, p)
                if toks[p] != ('OP', ')'):
                    while True:
                        av, p = self.parse_and(toks, p)
                        args.append(av)
                        p = self.skip_ws(toks, p)
                        if toks[p] == ('OP', ','):
                            p += 1
                            continue
                        break
                assert toks[p] == ('OP', ')')
                return self.call_func(name.lower(), args), p + 1
            return self.get_var(name), pos + 1
        raise RuntimeError(f"Unexpected token {t} at {pos}")

    def bind_stdin_once(self):
        if not self.stdin_bound:
            if self.pending_stdin is None:
                raise AssertionError("STDIN access without active OVRDBF STDIN")
            self.stdin_lines = list(self.pending_stdin)
            self.stdin_pos = 0
            self.stdin_bound = True

    def call_func(self, name, args):
        if name == 'strip':
            s = str(args[0])
            opt = str(args[1]).upper() if len(args) >= 2 else 'B'
            if opt == 'T':
                return s.rstrip()
            if opt == 'L':
                return s.lstrip()
            return s.strip()
        if name == 'length':
            return str(len(str(args[0])))
        if name == 'substr':
            s = str(args[0])
            start = int(self.num(args[1])) - 1
            if len(args) >= 3:
                ln = int(self.num(args[2]))
                return s[start:start + ln]
            return s[start:]
        if name == 'pos':
            needle = str(args[0])
            hay = str(args[1])
            idx = hay.find(needle)
            return str(idx + 1 if idx >= 0 else 0)
        if name == 'verify':
            s = str(args[0])
            ref = str(args[1])
            for i, ch in enumerate(s):
                if ch not in ref:
                    return str(i + 1)
            return '0'
        if name == 'right':
            s = str(args[0])
            n = int(self.num(args[1]))
            pad = str(args[2]) if len(args) >= 3 else ' '
            if len(s) >= n:
                return s[-n:]
            return pad * (n - len(s)) + s
        if name == 'trunc':
            return str(int(self.num(args[0])))
        if name == 'queued':
            return str(len(self.ext_queue))
        if name == 'date':
            assert args[0].upper() == 'S'
            return self.date_str
        if name == 'random':
            lo = int(self.num(args[0]))
            hi = int(self.num(args[1]))
            val = self.rand_vals[self.rand_idx % len(self.rand_vals)]
            self.rand_idx += 1
            return str(lo + (val % (hi - lo + 1)))
        if name == 'time':
            opt = args[0].upper()
            if opt == 'R':
                self.t0 = self.clock_fn()
                return '0'
            if opt == 'E':
                if self.t0 is None:
                    self.t0 = self.clock_fn()
                return str(self.clock_fn() - self.t0)
            if opt == 'L':
                return self.time_l_fn()
            if opt == 'N':
                return self.time_l_fn()[:8]
            raise RuntimeError(f"Unsupported time({opt})")
        if name in self.labels:
            return self.call_proc(name, args)
        raise RuntimeError(f"Unknown REXX function (e.g. LINES not in REXX/400): {name}")

    def call_proc(self, label, args):
        idx = self.labels[label]
        hdr = self.stmts[idx]
        m = re.match(r'^[a-zA-Z_][a-zA-Z0-9_]*:\s*procedure\s+expose\s+(.*)$', hdr, re.I)
        exposed_vars = set()
        exposed_stems = set()
        if m:
            for w in m.group(1).split():
                wl = w.lower()
                if wl.endswith('.'):
                    exposed_stems.add(wl)
                else:
                    exposed_vars.add(wl)
        saved_vars = self.vars
        saved_stems = self.stems
        new_vars = {k: saved_vars[k] for k in exposed_vars if k in saved_vars}
        new_stems = {k: saved_stems.setdefault(k, {}) for k in exposed_stems}
        self.vars = new_vars
        self.stems = new_stems
        self.proc_args = [str(a) for a in args]
        try:
            self.exec_block(idx + 1, len(self.stmts))
        except RexxReturn as ret:
            for k in exposed_vars:
                if k in self.vars:
                    saved_vars[k] = self.vars[k]
            self.vars = saved_vars
            self.stems = saved_stems
            return ret.val
        self.vars = saved_vars
        self.stems = saved_stems
        return ''

    def find_matching_end(self, start):
        depth = 0
        i = start
        while i < len(self.stmts):
            s = self.stmts[i]
            sl = s.lower()
            if sl == 'do' or sl.startswith('do ') or sl.endswith(' do') or sl == 'select':
                depth += 1
            elif sl == 'end':
                depth -= 1
                if depth == 0:
                    return i
            i += 1
        raise RuntimeError(f"Unmatched DO/SELECT at {start}: {self.stmts[start]}")

    def exec_block(self, start, end):
        i = start
        while i < end:
            i = self.exec_stmt(i, end)

    def exec_stmt(self, i, end):
        s = self.stmts[i]
        sl = s.lower()

        if re.match(r'^[a-zA-Z_][a-zA-Z0-9_]*:', s):
            return end

        if sl.startswith('numeric digits'):
            return i + 1
        if sl == 'nop':
            return i + 1
        if sl == 'iterate':
            raise RexxSignal('ITERATE')
        if sl == 'leave':
            raise RexxSignal('LEAVE')
        if sl.startswith('exit '):
            code = int(self.num(self.eval_expr(s[5:].strip())))
            raise RexxExit(code)
        if sl == 'return':
            raise RexxReturn('')
        if sl.startswith('return '):
            val = self.eval_expr(s[7:].strip())
            raise RexxReturn(val)
        if sl.startswith('say '):
            self.output.append(str(self.eval_expr(s[4:].strip())))
            return i + 1
        if sl.startswith('push '):
            self.ext_queue.insert(0, str(self.eval_expr(s[5:].strip())))
            return i + 1
        if sl.startswith('address command '):
            cmd = str(self.eval_expr(s[16:].strip()))
            rc, new_stdin = self.cmd_handler(cmd, self.ext_queue)
            self.set_var('rc', rc)
            if new_stdin is not None:
                if new_stdin == '__CLEAR__':
                    self.pending_stdin = None
                else:
                    self.pending_stdin = new_stdin
            return i + 1
        if sl.startswith('parse upper arg '):
            names = s[16:].strip().split()
            src = self.arg_str.upper().lstrip()
            if len(names) == 1:
                self.set_var(names[0], src)
            else:
                cur = src
                for idx_n, nm in enumerate(names):
                    if idx_n == len(names) - 1:
                        self.set_var(nm, cur)
                    else:
                        sp = cur.split(None, 1)
                        self.set_var(nm, sp[0] if len(sp) >= 1 else '')
                        cur = sp[1] if len(sp) >= 2 else ''
            return i + 1
        if sl.startswith('parse arg '):
            names = [x.strip() for x in s[10:].split(',')]
            for idx_a, nm in enumerate(names):
                self.set_var(nm, self.proc_args[idx_a] if idx_a < len(self.proc_args) else '')
            return i + 1
        if sl.startswith('parse linein '):
            var = s[13:].strip()
            self.bind_stdin_once()
            if self.stdin_pos < len(self.stdin_lines):
                self.set_var(var, self.stdin_lines[self.stdin_pos])
                self.stdin_pos += 1
            else:
                self.set_var(var, '')
            return i + 1
        if sl.startswith('parse pull '):
            var = s[11:].strip()
            if not self.ext_queue:
                raise AssertionError("PARSE PULL on empty external queue")
            self.set_var(var, self.ext_queue.pop(0))
            return i + 1
        if sl.startswith('parse var '):
            rest = s[10:].strip()
            parts = rest.split()
            src = self.get_var(parts[0]).lstrip()
            targets = parts[1:]
            cur = src
            for idx_t, nm in enumerate(targets):
                if idx_t == len(targets) - 1:
                    self.set_var(nm, cur)
                else:
                    sp = cur.split(None, 1)
                    self.set_var(nm, sp[0] if len(sp) >= 1 else '')
                    cur = sp[1] if len(sp) >= 2 else ''
            return i + 1

        if sl.startswith('do while '):
            cond = s[9:].strip()
            end_idx = self.find_matching_end(i)
            while self.eval_expr(cond) == '1':
                try:
                    self.exec_block(i + 1, end_idx)
                except RexxSignal as sig:
                    if sig.kind == 'ITERATE':
                        continue
                    if sig.kind == 'LEAVE':
                        break
            return end_idx + 1

        m_for = re.match(
            r'^do\s+(\w+)\s*=\s*(.+?)\s+to\s+(.+?)(?:\s+by\s+(.+))?$', sl
        )
        if m_for:
            var = m_for.group(1)
            lo = int(self.num(self.eval_expr(m_for.group(2))))
            hi = int(self.num(self.eval_expr(m_for.group(3))))
            step = int(self.num(self.eval_expr(m_for.group(4)))) if m_for.group(4) else 1
            end_idx = self.find_matching_end(i)
            v = lo
            while (v <= hi if step > 0 else v >= hi):
                self.set_var(var, str(v))
                try:
                    self.exec_block(i + 1, end_idx)
                except RexxSignal as sig:
                    if sig.kind == 'ITERATE':
                        v += step
                        continue
                    if sig.kind == 'LEAVE':
                        break
                v += step
            return end_idx + 1

        if sl == 'select':
            end_idx = self.find_matching_end(i)
            j = i + 1
            matched = False
            while j < end_idx:
                st = self.stmts[j]
                stl = st.lower()
                if stl.startswith('when '):
                    m = re.match(r'^when\s+(.*?)\s+then\s+(.*)$', st, re.I)
                    cond, body = m.group(1), m.group(2).strip()
                    if body.lower() == 'do':
                        b_end = self.find_matching_end(j)
                        if not matched and self.eval_expr(cond) == '1':
                            self.exec_block(j + 1, b_end)
                            matched = True
                        j = b_end + 1
                    else:
                        if not matched and self.eval_expr(cond) == '1':
                            self.exec_inline(body)
                            matched = True
                        j += 1
                elif stl.startswith('otherwise'):
                    body = st[9:].strip()
                    if body.lower() == 'do':
                        b_end = self.find_matching_end(j)
                        if not matched:
                            self.exec_block(j + 1, b_end)
                            matched = True
                        j = b_end + 1
                    else:
                        if not matched and body:
                            self.exec_inline(body)
                            matched = True
                        j += 1
                else:
                    raise RuntimeError(f"Unexpected in SELECT: {st}")
            return end_idx + 1

        if sl.startswith('if '):
            return self.exec_if_chain(i, end)

        m_asgn = re.match(r'^([a-zA-Z_][a-zA-Z0-9_.]*)\s*=\s*(.*)$', s)
        if m_asgn:
            self.set_var(m_asgn.group(1), self.eval_expr(m_asgn.group(2)))
            return i + 1

        raise RuntimeError(f"Unsupported REXX statement at {i}: {s}")

    def exec_inline(self, body):
        saved = self.stmts
        self.stmts = [body]
        try:
            self.exec_stmt(0, 1)
        finally:
            self.stmts = saved

    def exec_if_chain(self, i, end):
        branches = []
        j = i
        while j < end:
            st = self.stmts[j]
            stl = st.lower()
            if j == i:
                m = re.match(r'^if\s+(.*?)\s+then(?:\s+(.*))?$', st, re.I)
                cond = m.group(1)
                body = (m.group(2) or '').strip()
            elif stl.startswith('else if '):
                m = re.match(r'^else\s+if\s+(.*?)\s+then(?:\s+(.*))?$', st, re.I)
                cond = m.group(1)
                body = (m.group(2) or '').strip()
            elif stl == 'else' or stl.startswith('else '):
                cond = None
                body = st[4:].strip()
            else:
                break

            if body.lower() == 'do':
                b_end = self.find_matching_end(j)
                branches.append((cond, ('block', j + 1, b_end)))
                j = b_end + 1
            elif body == '':
                branches.append((cond, ('block', j + 1, j + 2)))
                j = j + 2
            else:
                branches.append((cond, ('inline', body)))
                j = j + 1

            if cond is None:
                break

        for cond, action in branches:
            if cond is None or self.eval_expr(cond) == '1':
                if action[0] == 'block':
                    self.exec_block(action[1], action[2])
                else:
                    self.exec_inline(action[1])
                break
        return j


def make_fild0100(bytes_ret=400, is_lf=False, maxmbrs=0, rcdlen=100, buf_len=400):
    buf = bytearray(buf_len)
    struct.pack_into('>I', buf, 0, bytes_ret)
    buf[8] = 0x20 if is_lf else 0x00
    if buf_len >= 43:
        struct.pack_into('>H', buf, 41, maxmbrs & 0xFFFF)
    if buf_len >= 306:
        struct.pack_into('>H', buf, 304, rcdlen & 0xFFFF)
    return bytes(buf)


def write_fild0100(tag, **kwargs):
    p = os.path.join(tmp_dir, f"fild0100_{tag}.bin")
    with open(p, 'wb') as fp:
        fp.write(make_fild0100(**kwargs))
    return p


def parse_kv(lines):
    kv = {}
    for ln in lines:
        if '=' in ln and not ln.startswith('BMSUITE DRIVER ERROR:'):
            k, v = ln.split('=', 1)
            kv[k] = v
    return kv


def run_driver(parm, *,
               clock_steps=None,
               time_l_str='10:15:30.123456',
               existing_objs=None,
               shared_files=None,
               shared_maxmbrs=None,
               file_fild_bins=None,
               crtpf_race_once=False,
               simulate_diagnostic_only_strrexprc=False,
               fail_dltovr_stdin=False,
               disc_rc='0',
               disc_lines=None,
               rmvm_rc='0',
               extra_worker_args=None,
               date_str='20261221',
               rand_seq=None,
               ext_queue=None, existing_pgm_text=None):
    clock_vals = list(clock_steps) if clock_steps is not None else [0]
    clock_idx = [0]

    def clock_fn():
        idx = clock_idx[0]
        if idx < len(clock_vals) - 1:
            clock_idx[0] += 1
        return clock_vals[idx]

    objs = set(existing_objs if existing_objs is not None else [
        'BMSUITE/QREXSRC(BMBUILD)',
        'BMSUITE/QREXSRC(BMREAD)',
        'BMSUITE/QCSRC(BMHELLO)',
        'BMSUITE/QCSRC(BMDISC)',
        'BMSUITE/QCSRC(BMPRIM)',
        'BMSUITE/H(BMPRIM)',
        'BMSUITE/QCSRC(BMSTAT)',
        'BMSUITE/QCSRC(BMRSLT)',
        'BMSUITE/H(BMRSLT)',
        'BMSUITE/QCSRC(BMSTUB)',
        'BMSUITE/QCSRC(BMCOL)',
        'BMSUITE/QCSRC(BMPOOL)',
        'BMSUITE/BMHELLO:*PGM',
        'BMSUITE/BMDISC:*PGM',
        'BMSUITE/BMPRIM:*MODULE',
        'BMSUITE/BMPRIM:*PGM',
        'BMSUITE/BMSTAT:*PGM',
        'BMSUITE/BMRSLT:*PGM',
        'BMSUITE/BMSTUB:*PGM',
        'BMSUITE/BMCOL:*PGM',
        'BMSUITE/BMPOOL:*PGM',
    ])
    files = shared_files if shared_files is not None else {}
    pgm_text = dict(existing_pgm_text) if existing_pgm_text is not None else {}
    fild_bins = file_fild_bins if file_fild_bins is not None else {}
    maxmbrs_map = shared_maxmbrs if shared_maxmbrs is not None else {}
    stdout_target = [None]
    cmd_log = []
    race_state = [crtpf_race_once]

    def init_pf(fn, cmd):
        m_mbr = re.search(r'MBR\(([^)]+)\)', cmd)
        m_max = re.search(r'MAXMBRS\(([^)]+)\)', cmd)
        m_rcd = re.search(r'RCDLEN\(([^)]+)\)', cmd)
        # OS/400 CRTPF defaults to MAXMBRS(1); 0 is reserved for explicit *NOMAX.
        # Numeric MAXMBRS(0) is invalid on OS/400 and must be rejected!
        if not m_max:
            maxm = 1
        elif m_max.group(1) == '*NOMAX':
            maxm = 0
        else:
            val_m = int(m_max.group(1))
            if val_m < 1:
                return False
            maxm = val_m
        rcdl = int(m_rcd.group(1)) if m_rcd else 100
        files[fn] = {}
        maxmbrs_map[fn] = maxm
        if fn not in fild_bins:
            fild_bins[fn] = write_fild0100(fn.replace('/', '_'), maxmbrs=maxm, rcdlen=rcdl)
        # OS/400 CRTPF defaults to MBR(*FILE) unless MBR(*NONE) is specified!
        init_mbr = m_mbr.group(1) if m_mbr else fn.split('/', 1)[1]
        if init_mbr != '*NONE':
            p = os.path.join(tmp_dir, f"{fn.replace('/', '_')}_{init_mbr}_{len(cmd_log)}.txt")
            with open(p, 'w', encoding='ascii') as fp:
                fp.write('')
            files[fn][init_mbr] = p
        return True

    def cmd_handler(cmd, cur_queue):
        cmd_log.append(cmd)
        if cmd.startswith('CHKOBJ '):
            m_obj = re.search(r'OBJ\(([^)]+)\)', cmd)
            m_typ = re.search(r'OBJTYPE\(([^)]+)\)', cmd)
            m_mbr = re.search(r'MBR\(([^)]+)\)', cmd)
            obj = m_obj.group(1)
            typ = m_typ.group(1) if m_typ else ''
            if m_mbr:
                mbr = m_mbr.group(1)
                if obj in files:
                    return ('0' if mbr in files[obj] else 'CPF9815'), None
                key = f"{obj}({mbr})"
                return ('0' if key in objs else 'CPF9815'), None
            if typ == '*FILE' and obj in files:
                return '0', None
            if f"{obj}:{typ}" in objs or obj in objs:
                return '0', None
            return 'CPF9801', None

        if cmd.startswith('CRTPF '):
            m_f = re.search(r'FILE\(([^)]+)\)', cmd)
            fn = m_f.group(1)
            if race_state[0]:
                race_state[0] = False
                if not init_pf(fn, cmd):
                    return 'CPD0082', None
                return 'CPF5813', None
            if not init_pf(fn, cmd):
                return 'CPD0082', None
            return '0', None

        if cmd.startswith('ALCOBJ ') or cmd.startswith('DLCOBJ '):
            return '0', None

        if cmd.startswith('ADDPFM '):
            m_f = re.search(r'FILE\(([^)]+)\)', cmd)
            m_m = re.search(r'MBR\(([^)]+)\)', cmd)
            fn, mbr = m_f.group(1), m_m.group(1)
            if mbr in files[fn]:
                return 'CPF5812', None
            # Default missing metadata safely to 1 (0 is reserved for explicit *NOMAX).
            maxm = maxmbrs_map.get(fn, 1)
            if maxm > 0 and len(files[fn]) >= maxm:
                return 'CPF7306', None
            p = os.path.join(tmp_dir, f"{fn.replace('/', '_')}_{mbr}_{len(cmd_log)}.txt")
            with open(p, 'w', encoding='ascii') as fp:
                fp.write('')
            files[fn][mbr] = p
            return '0', None

        if cmd.startswith('RMVM '):
            m_f = re.search(r'FILE\(([^)]+)\)', cmd)
            m_m = re.search(r'MBR\(([^)]+)\)', cmd)
            fn, mbr = m_f.group(1), m_m.group(1)
            if rmvm_rc != '0':
                return rmvm_rc, None
            files.get(fn, {}).pop(mbr, None)
            return '0', None

        if cmd.startswith('DLTF '):
            m_f = re.search(r'FILE\(([^)]+)\)', cmd)
            fn = m_f.group(1)
            objs.discard(f"{fn}:*FILE")
            files.pop(fn, None)
            return '0', None

        if cmd.startswith('CRTDTAARA '):
            m_d = re.search(r'DTAARA\(([^)]+)\)', cmd)
            m_tx = re.search(r"TEXT\('([^']*)'\)", cmd)
            dname = m_d.group(1)
            objs.add(f"{dname}:*DTAARA")
            if m_tx:
                pgm_text[f"{dname}:*DTAARA"] = m_tx.group(1)
            return '0', None

        if cmd.startswith('DLTDTAARA '):
            m_d = re.search(r'DTAARA\(([^)]+)\)', cmd)
            objs.discard(f"{m_d.group(1)}:*DTAARA")
            return '0', None

        if cmd.startswith('DSPOBJD '):
            m_o = re.search(r'OBJ\(([^/]+)/([^)]+)\)', cmd)
            m_t = re.search(r'OBJTYPE\(([^)]+)\)', cmd)
            m_out = re.search(r'OUTFILE\(([^)]+)\)', cmd)
            olib, onam, ofn = m_o.group(1), m_o.group(2), m_out.group(1)
            otype = m_t.group(1) if m_t else '*PGM'
            om = ofn.split('/', 1)[1]
            # QADSPOBJ record: lib at 1-based 14..23 (0-based 13:23),
            # name at 24..33 (23:33), ODOBTX at 1-based 59..108 (0-based 58:108).
            rec = bytearray(b' ' * 120)
            rec[13:23] = olib.encode('ascii').ljust(10)[:10]
            rec[23:33] = onam.encode('ascii').ljust(10)[:10]
            otxt = pgm_text.get(f"{olib}/{onam}:{otype}", '')
            rec[58:108] = otxt.encode('ascii').ljust(50)[:50]
            p = os.path.join(tmp_dir, f"dspobjd_{len(cmd_log)}.txt")
            with open(p, 'w', encoding='ascii') as fp:
                fp.write(rec.decode('ascii') + '\n')
            files[ofn] = {om: p}
            objs.add(f"{ofn}:*FILE")
            return '0', None

        if cmd.startswith('DLTPGM '):
            m_p = re.search(r'PGM\(([^)]+)\)', cmd)
            objs.discard(f"{m_p.group(1)}:*PGM")
            return '0', None

        if cmd.startswith('DLTMOD '):
            m_m = re.search(r'MODULE\(([^)]+)\)', cmd)
            objs.discard(f"{m_m.group(1)}:*MODULE")
            return '0', None

        if cmd.startswith('CRTCMOD '):
            m_m = re.search(r'MODULE\(([^)]+)\)', cmd)
            objs.add(f"{m_m.group(1)}:*MODULE")
            return '0', None

        if cmd.startswith('CRTBNDC '):
            m_p = re.search(r'PGM\(([^)]+)\)', cmd)
            objs.add(f"{m_p.group(1)}:*PGM")
            return '0', None

        if cmd.startswith('OVRDBF FILE(STDOUT) '):
            m_f = re.search(r'TOFILE\(([^)]+)\)', cmd)
            m_m = re.search(r'MBR\(([^)]+)\)', cmd)
            stdout_target[0] = files[m_f.group(1)][m_m.group(1)]
            return '0', None

        if cmd == 'DLTOVR FILE(STDOUT)':
            stdout_target[0] = None
            return '0', None

        if cmd.startswith('OVRDBF FILE(STDIN) '):
            m_f = re.search(r'TOFILE\(([^)]+)\)', cmd)
            m_m = re.search(r'MBR\(([^)]+)\)', cmd)
            fn = m_f.group(1)
            mbr = m_m.group(1) if m_m else fn.split('/', 1)[1]
            p = files[fn][mbr]
            # Pad each record to fixed 100 columns for RCDLEN(100) PF; keep full
            # width for QADSPOBJ (QTEMP/BMBLDOBJ) records.
            with open(p, 'r', encoding='ascii') as fp:
                if fn == 'QTEMP/BMBLDOBJ':
                    lines = [ln.rstrip('\r\n') for ln in fp.readlines()]
                else:
                    lines = [ln.rstrip('\r\n').ljust(100)[:100] for ln in fp.readlines()]
            return '0', lines

        if cmd.startswith('DLTOVR FILE(STDIN)'):
            if fail_dltovr_stdin:
                return 'CPF9841', None
            return '0', '__CLEAR__'

        if cmd.startswith('STRREXPRC SRCMBR(BMREAD)'):
            m_p = re.search(r"PARM\('([^']*)'\)", cmd)
            rd_runner = RexxRunner(bmread_src, cmd_handler, clock_fn, ext_queue=cur_queue)
            rd_rc, _ = rd_runner.run(m_p.group(1))
            return str(rd_rc), None

        if cmd.startswith('STRREXPRC SRCMBR(BMBUILD)'):
            assert stdout_target[0] is None, "REXX/400 does not support OVRDBF STDOUT to PF"
            m_p = re.search(r"PARM\('([^']*)'\)", cmd)
            bl_runner = RexxRunner(bmbuild_src, cmd_handler, clock_fn, ext_queue=cur_queue)
            bl_rc, _ = bl_runner.run(m_p.group(1))
            if simulate_diagnostic_only_strrexprc:
                return '0', None
            return ('0' if bl_rc == 0 else 'CPF7CFF'), None

        if cmd.startswith('CALL PGM('):
            m_p = re.search(r'PGM\(([^)]+)\)', cmd)
            pgm = m_p.group(1)
            if pgm.endswith('/BMDISC'):
                lines_out = disc_lines if disc_lines is not None else [
                    'DISCOVERY_STATUS=OK',
                    'THREADS=4',
                ]
                if stdout_target[0] is not None:
                    # Enforce fixed 100-column PF record width on write!
                    with open(stdout_target[0], 'w', encoding='ascii') as fp:
                        for ln in lines_out:
                            fp.write(ln[:100] + '\n')
                return disc_rc, None
            m_args = re.search(r'PARM\((.*)\)$', cmd)
            wargs = shlex.split(m_args.group(1))
            kv_a = dict(a.split('=', 1) for a in wargs)
            op = kv_a.get('OP', 'WORK')
            invoke = [bmstub_bin] + wargs
            if op == 'CHECK_EXCH':
                fb = fild_bins.get(kv_a['EXCH_FILE'])
                if fb is None:
                    fb = write_fild0100('default_ok', maxmbrs=0, rcdlen=100)
                invoke.append(f"FILD0100_FILE={fb}")
            elif op in ('INIT_SEQ', 'NEXT_SEQ'):
                seq_p = files[kv_a['SEQ_FILE']]['SEQ']
                invoke.append(f"SEQ_HOST_PATH={seq_p}")
            else:
                exch_path = files[kv_a['EXCH_FILE']][kv_a['EXCH_MBR']]
                invoke.append(f"EXCH_HOST_PATH={exch_path}")
                if extra_worker_args and op == 'WORK' and 'RESERVE_OWNER=1' not in wargs:
                    invoke.extend(extra_worker_args)
            res = subprocess.run(invoke, capture_output=True, text=True)
            if stdout_target[0] is not None and res.stdout:
                # Enforce fixed 100-column PF record width on write!
                with open(stdout_target[0], 'w', encoding='ascii') as fp:
                    for ln in res.stdout.splitlines():
                        fp.write(ln[:100] + '\n')
            if res.returncode != 0:
                return 'CPF9898', None
            return '0', None

        raise RuntimeError(f"Unhandled mock command: {cmd}")

    q_copy = list(ext_queue) if ext_queue is not None else []
    runner = RexxRunner(
        bmdrv_src, cmd_handler, clock_fn,
        date_str=date_str, time_l_fn=(lambda: time_l_str),
        rand_seq=rand_seq, ext_queue=q_copy,
    )
    if parm == '__RETURN_HANDLER__':
        return cmd_handler
    rc, out = runner.run(parm)
    return rc, out, parse_kv(out), cmd_log, files, runner.ext_queue


# --- Round 5 Test 1: Clean library BUILD=YES + MBR(SEQ) MAXMBRS(1) + 100-char payload ---
payload_100 = 'NOTE=' + ('X' * 95)
assert len(payload_100) == 100
poison_queue = ['', 'EXCH_END=1', 'CALLER_OWNED_DATA']
rc, out, kv, cmds, _, q_after = run_driver(
    'RELEASE=V3R2M0 BUILD=YES DISCOVER=YES',
    existing_objs=[
        'BMSUITE/QREXSRC(BMBUILD)', 'BMSUITE/QREXSRC(BMREAD)',
        'BMSUITE/QCSRC(BMHELLO)', 'BMSUITE/QCSRC(BMDISC)',
        'BMSUITE/QCSRC(BMPRIM)', 'BMSUITE/H(BMPRIM)',
        'BMSUITE/QCSRC(BMSTAT)', 'BMSUITE/QCSRC(BMRSLT)',
        'BMSUITE/H(BMRSLT)', 'BMSUITE/QCSRC(BMSTUB)',
        'BMSUITE/QCSRC(BMCOL)', 'BMSUITE/QCSRC(BMPOOL)',
    ],
    disc_lines=['DISCOVERY_STATUS=OK', 'THREADS=4', payload_100],
    ext_queue=poison_queue,
)
assert rc == 0, out
assert kv['BUILD_STATUS'] == 'OK' and kv['DISCOVERY_STATUS'] == 'OK'
assert kv['RUN STATUS'] == 'SUCCESS' and q_after == poison_queue

# --- Round 5 Test 2: DRYRUN=YES publishes RUN_ID=*DRYRUN (no duplicate fake ID) ---
rc, out, kv, cmds, _, _ = run_driver('RELEASE=V3R2M0 JOBNUM=123456 RUNSEQ=7 DRYRUN=YES')
assert rc == 0 and kv['RUN_ID'] == '*DRYRUN' and kv['RUN STATUS'] == 'DRYRUN' and cmds == []

# --- Round 5 Test 3: Binary FILD0100 decoder tests (offset 41 & 304 & truncated) ---
for tag, kw in [
    ('short80', {'rcdlen': 80, 'maxmbrs': 0}),
    ('lf', {'is_lf': True, 'rcdlen': 100, 'maxmbrs': 0}),
    ('maxmbrs1', {'rcdlen': 100, 'maxmbrs': 1}),
    ('negmax', {'rcdlen': 100, 'maxmbrs': 0xFFFF}),
    ('trunc', {'bytes_ret': 200, 'rcdlen': 100, 'maxmbrs': 0}),
]:
    fb = write_fild0100(tag, **kw)
    rc, out, kv, cmds, _, _ = run_driver(
        'RELEASE=V3R2M0 DISCOVER=NO',
        shared_files={'QTEMP/BMEXCH': {}},
        file_fild_bins={'QTEMP/BMEXCH': fb},
    )
    assert rc == 8 and any('INCOMPATIBLE EXCHANGE PF' in l for l in out), tag

# --- Round 5 Test 4: Exhausted BMRUNSEQ fails closed AND cleans up temporary S member ---
seq_full = os.path.join(tmp_dir, 'seq_full.txt')
with open(seq_full, 'w', encoding='ascii') as fp:
    fp.write('0000999999\n')
shared_exh = {'BMSUITE/BMRUNSEQ': {'SEQ': seq_full}}
rc, out, kv, cmds, files, _ = run_driver('RELEASE=V3R2M0 DISCOVER=NO', shared_files=shared_exh)
assert rc == 8 and kv['RUN STATUS'] == 'FAILED'
# Temporary S-prefixed member must have been removed by common cleanup path!
s_left = [m for m in files.get('QTEMP/BMEXCH', {}) if m.startswith('S')]
assert s_left == [], f"Temporary S member leaked on NEXT_SEQ failure: {s_left}"

# --- Round 5 Test 5: 1-to-1 monotonic RUN_ID (RUNSEQ 4321 vs 4320 & same JOBNUM) ---
shared_env = {}
rc1, _, kv1, _, _, _ = run_driver(
    'RELEASE=V3R2M0 DISCOVER=NO RUNSEQ=4321',
    shared_files=shared_env, time_l_str='10:15:30.123456',
)
shared_env.pop('QTEMP/BMEXCH', None)
rc2, _, kv2, _, _, _ = run_driver(
    'RELEASE=V3R2M0 DISCOVER=NO RUNSEQ=4320',
    shared_files=shared_env, time_l_str='10:15:30.123456',
)
assert rc1 == 0 and rc2 == 0 and kv1['RUN_ID'].endswith('_000001') and kv2['RUN_ID'].endswith('_000002')

# --- Round 5 Test 6: BMREAD blank-before-failure, exact 256 OK, 257 OVERFLOW ---
rc, out, kv, _, _, _ = run_driver(
    'RELEASE=V3R2M0 DISCOVER=NO', extra_worker_args=['SIM_BLANK_TRAILING_FAIL=1']
)
assert rc == 8 and any('TRAILING RECORD AFTER EXCH_END' in l for l in out)

rc, out, kv, _, _, _ = run_driver(
    'RELEASE=V3R2M0 DISCOVER=YES',
    disc_lines=['DISCOVERY_STATUS=OK', 'THREADS=4'] + ['PAD=1'] * 254,
)
assert rc == 0 and kv['RUN STATUS'] == 'SUCCESS'

rc, out, kv, _, _, _ = run_driver(
    'RELEASE=V3R2M0 DISCOVER=YES',
    disc_lines=['DISCOVERY_STATUS=OK', 'THREADS=4'] + ['PAD=1'] * 255,
)
assert rc == 8 and any('OVERFLOW 256' in l for l in out)

# --- Round 5 Test 7: Fractional START_TIME (58.800 + 0.300 -> 0.900s < 1s -> skip CALL) ---
rc, out, kv, cmds, _, _ = run_driver(
    'RELEASE=V3R2M0 DISCOVER=NO BUDGET=120 START_DATE=20261221 START_TIME=101500',
    date_str='20261221', time_l_str='10:15:58.800000',
    clock_steps=[0, 0.1, 0.2, 0.3, 0.3, 0.3],
)
assert rc == 8 and kv['BUDGET_STATUS'] == 'EXHAUSTED'
wcalls = [c for c in cmds if 'CALL PGM(BMSUITE/BMSTUB)' in c and 'WORKLOAD=STUB' in c and 'RESERVE_OWNER=1' not in c]
assert wcalls == []

# --- Round 6 Test: 100-char payload with trailing space at col 80 (79 A + ' ' + 20 B) ---
payload_space80 = ('A' * 79) + ' ' + ('B' * 20)
assert len(payload_space80) == 100
p_src = os.path.join(tmp_dir, 'space80_src.txt')
p_dmp = os.path.join(tmp_dir, 'space80_dmp.txt')
with open(p_src, 'w', encoding='ascii') as fp:
    fp.write(payload_space80 + '\n')
with open(p_dmp, 'w', encoding='ascii') as fp:
    fp.write('')
s80_files = {'QTEMP/BMEXCH': {'R153012300': p_src, 'M153012300': p_dmp}}
s80_out_target = [None]
def s80_cmd(cmd, q):
    if cmd.startswith('OVRDBF FILE(STDOUT)'):
        s80_out_target[0] = p_dmp
        return '0', None
    if cmd == 'DLTOVR FILE(STDOUT)':
        s80_out_target[0] = None
        return '0', None
    if cmd.startswith('OVRDBF FILE(STDIN)'):
        with open(p_dmp, 'r', encoding='ascii') as fp:
            return '0', [ln.rstrip('\r\n').ljust(100)[:100] for ln in fp.readlines()]
    if cmd == 'DLTOVR FILE(STDIN)':
        return '0', '__CLEAR__'
    if cmd.startswith('CALL PGM('):
        m_args = re.search(r'PARM\((.*)\)$', cmd)
        wargs = shlex.split(m_args.group(1))
        res = subprocess.run([bmstub_bin] + wargs + [f"EXCH_HOST_PATH={p_src}"],
                             capture_output=True, text=True)
        with open(s80_out_target[0], 'w', encoding='ascii') as fp:
            for ln in res.stdout.splitlines():
                fp.write(ln[:100] + '\n')
        return ('0' if res.returncode == 0 else 'CPF9898'), None
    raise RuntimeError(cmd)
s80_q = []
s80_rr = RexxRunner(bmread_src, s80_cmd, lambda: 0, ext_queue=s80_q)
s80_rc, _ = s80_rr.run('BMSUITE QTEMP/BMEXCH R153012300 M153012300')
assert s80_rc == 0 and s80_q == ['BMREAD_OK 1', payload_space80], f"Corrupted 100-char record: {s80_q!r}"

# --- Round 7 Test: Exercise run_driver's ACTUAL cmd_handler for omitted MAXMBRS & MAXMBRS(0) ---
p_shared_files = {}
p_shared_max = {}
actual_handler_1 = run_driver('__RETURN_HANDLER__', shared_files=p_shared_files, shared_maxmbrs=p_shared_max)
probe_crt_src = """
address command 'CRTPF FILE(QTEMP/TDEF) RCDLEN(100)'
say 'CRT='rc
address command 'ADDPFM FILE(QTEMP/TDEF) MBR(M2)'
say 'ADD='rc
address command 'CRTPF FILE(QTEMP/TZERO) RCDLEN(100) MAXMBRS(0)'
say 'ZERO='rc
address command 'CRTPF FILE(QTEMP/TNOMAX) RCDLEN(100) MAXMBRS(*NOMAX)'
say 'NOMAX='rc
address command 'ADDPFM FILE(QTEMP/TNOMAX) MBR(M2)'
say 'NOMAX_ADD='rc
exit 0
"""
pr_rc, pr_out = RexxRunner(probe_crt_src, actual_handler_1, lambda: 0).run('')
assert pr_rc == 0 and pr_out == [
    'CRT=0', 'ADD=CPF7306', 'ZERO=CPD0082', 'NOMAX=0', 'NOMAX_ADD=0'
], pr_out
# Fresh second invocation sharing PF state must STILL enforce MAXMBRS(1) on TDEF
# AND preserve MAXMBRS(*NOMAX) on TNOMAX (proving shared_maxmbrs is persisted)!
actual_handler_2 = run_driver('__RETURN_HANDLER__', shared_files=p_shared_files, shared_maxmbrs=p_shared_max)
pr2_src = (
    "address command 'ADDPFM FILE(QTEMP/TDEF) MBR(M3)'\n"
    "say 'ADD2='rc\n"
    "address command 'ADDPFM FILE(QTEMP/TNOMAX) MBR(M3)'\n"
    "say 'NOMAX2='rc\n"
    "exit 0\n"
)
pr2_rc, pr2_out = RexxRunner(pr2_src, actual_handler_2, lambda: 0).run('')
assert pr2_rc == 0 and pr2_out == ['ADD2=CPF7306', 'NOMAX2=0'], pr2_out

# --- Round 13 BMBUILD.REX ODOBTX exact slice & QTEMP/BMBLDOBJ collision tests ---
bm_srcs = [
    'BMSUITE/QCSRC(BMHELLO)', 'BMSUITE/QCSRC(BMDISC)',
    'BMSUITE/QCSRC(BMPRIM)', 'BMSUITE/H(BMPRIM)',
    'BMSUITE/QCSRC(BMSTAT)', 'BMSUITE/QCSRC(BMRSLT)',
    'BMSUITE/H(BMRSLT)', 'BMSUITE/QCSRC(BMSTUB)',
    'BMSUITE/QCSRC(BMCOL)', 'BMSUITE/QCSRC(BMPOOL)',
]
# 1. Foreign BMSUITE/BMPOOL *PGM (lib=BMSUITE at 14..23, text='FOREIGN APP' at 59..108)
# MUST be rejected and NOT deleted!
h_for = run_driver('__RETURN_HANDLER__',
                   existing_objs=bm_srcs + ['BMSUITE/BMPOOL:*PGM'],
                   existing_pgm_text={'BMSUITE/BMPOOL:*PGM': 'FOREIGN APP'})
b_rc, b_out = RexxRunner(bmbuild_src, h_for, lambda: 0).run('BMSUITE V3R2M0')
assert b_rc == 8 and any('FOREIGN BMPOOL *PGM COLLISION' in l for l in b_out), b_out
assert h_for('CHKOBJ OBJ(BMSUITE/BMPOOL) OBJTYPE(*PGM)', [])[0] == '0'
# 2. Suite-built BMSUITE/BMPOOL *PGM (text='BMSUITE BMPOOL') MUST be rebuilt
# under ALCOBJ *EXCL with CRTBNDC REPLACE(*YES) WITHOUT DLTPGM (preserving
# existing private authorities), while fresh builds use REPLACE(*NO)!
h_own = run_driver('__RETURN_HANDLER__',
                   existing_objs=bm_srcs + ['BMSUITE/BMPOOL:*PGM'],
                   existing_pgm_text={'BMSUITE/BMPOOL:*PGM': 'BMSUITE BMPOOL'})
own_cmds = []
priv_aut = {'BMSUITE/BMPOOL:*PGM': {'BENCHUSR': '*USE'}}
def h_own_track(cmd, q):
    own_cmds.append(cmd)
    if cmd.upper().startswith('DLTPGM PGM(BMSUITE/BMPOOL)'):
        priv_aut.pop('BMSUITE/BMPOOL:*PGM', None)
    return h_own(cmd, q)
b_rc2, b_out2 = RexxRunner(bmbuild_src, h_own_track, lambda: 0).run('BMSUITE V3R2M0')
assert b_rc2 == 0 and 'BUILD STATUS=SUCCESS' in b_out2, b_out2
assert any('CRTBNDC PGM(BMSUITE/BMPOOL)' in c and 'REPLACE(*YES)' in c for c in own_cmds)
assert not any('DLTPGM PGM(BMSUITE/BMPOOL)' in c for c in own_cmds)
assert priv_aut.get('BMSUITE/BMPOOL:*PGM') == {'BENCHUSR': '*USE'}
# Fresh build (BMPOOL absent) MUST use REPLACE(*NO)!
h_fresh = run_driver('__RETURN_HANDLER__', existing_objs=bm_srcs)
fresh_cmds = []
def h_fresh_track(cmd, q):
    fresh_cmds.append(cmd)
    return h_fresh(cmd, q)
b_rc_f, b_out_f = RexxRunner(bmbuild_src, h_fresh_track, lambda: 0).run('BMSUITE V3R2M0')
assert b_rc_f == 0 and 'BUILD STATUS=SUCCESS' in b_out_f, b_out_f
assert any('CRTBNDC PGM(BMSUITE/BMPOOL)' in c and 'REPLACE(*NO)' in c for c in fresh_cmds)
# 3. Pre-existing QTEMP/BMBLDOBJ MUST be rejected and NOT clobbered!
h_qcol = run_driver('__RETURN_HANDLER__',
                    existing_objs=bm_srcs + ['BMSUITE/BMPOOL:*PGM', 'QTEMP/BMBLDOBJ:*FILE'],
                    existing_pgm_text={'BMSUITE/BMPOOL:*PGM': 'BMSUITE BMPOOL'})
b_rc3, b_out3 = RexxRunner(bmbuild_src, h_qcol, lambda: 0).run('BMSUITE V3R2M0')
assert b_rc3 == 8 and any('EXISTING QTEMP/BMBLDOBJ COLLISION' in l for l in b_out3), b_out3
assert h_qcol('CHKOBJ OBJ(QTEMP/BMBLDOBJ) OBJTYPE(*FILE)', [])[0] == '0'
# 4. R18-8 / R20-7: Failed CRTBNDC followed by successful DLCOBJ preserves CRTBNDC MSGID!
h_dlt = run_driver('__RETURN_HANDLER__',
                   existing_objs=bm_srcs + ['BMSUITE/BMPOOL:*PGM'],
                   existing_pgm_text={'BMSUITE/BMPOOL:*PGM': 'BMSUITE BMPOOL'})
def h_crt_fail(cmd, q):
    if cmd.upper().startswith('CRTBNDC PGM(BMSUITE/BMPOOL)'):
        return 'CZM0613', None
    return h_dlt(cmd, q)
b_rc4, b_out4 = RexxRunner(bmbuild_src, h_crt_fail, lambda: 0).run('BMSUITE V3R2M0')
assert b_rc4 == 8 and any('CRTBNDC FAILED FOR BMSUITE/BMPOOL MSGID=CZM0613' in l for l in b_out4), b_out4
# 5. R21-7: Foreign BMBLDLK rejected before ALCOBJ; DLCOBJ failure blocks BMBUILD_OK!
h_flk = run_driver('__RETURN_HANDLER__',
                   existing_objs=bm_srcs + ['BMSUITE/BMBLDLK:*DTAARA'],
                   existing_pgm_text={'BMSUITE/BMBLDLK:*DTAARA': 'FOREIGN LOCK'})
flk_cmds = []
def h_flk_track(cmd, q):
    flk_cmds.append(cmd)
    return h_flk(cmd, q)
b_rc5, b_out5 = RexxRunner(bmbuild_src, h_flk_track, lambda: 0).run('BMSUITE V3R2M0')
assert b_rc5 == 8 and any('FOREIGN BMBLDLK *DTAARA COLLISION' in l for l in b_out5), b_out5
assert not any('ALCOBJ OBJ((BMSUITE/BMBLDLK' in c for c in flk_cmds)
h_dlc = run_driver('__RETURN_HANDLER__',
                   existing_objs=bm_srcs + ['BMSUITE/BMBLDLK:*DTAARA', 'BMSUITE/BMPOOL:*PGM'],
                   existing_pgm_text={'BMSUITE/BMBLDLK:*DTAARA': 'BMSUITE BMBLDLK',
                                      'BMSUITE/BMPOOL:*PGM': 'BMSUITE BMPOOL'})
def h_dlc_fail(cmd, q):
    if cmd.upper().startswith('DLCOBJ OBJ((BMSUITE/BMBLDLK'):
        return 'CPF1085', None
    return h_dlc(cmd, q)
q_dlc = []
b_rc6, b_out6 = RexxRunner(bmbuild_src, h_dlc_fail, lambda: 0, ext_queue=q_dlc).run(
    'BMSUITE V3R2M0 PUBLISH=TOK99')
assert b_rc6 == 8 and 'BUILD STATUS=FAILED' in b_out6 and not q_dlc, (b_out6, q_dlc)
# 6. R22-1: Diagnostic-only STRREXPRC rc=0 when _VOBJ rejects foreign BMPOOL
# (no QTEMP/BMBLDACK created) refuses CRTBNDC REPLACE(*YES); failed DLTF
# QTEMP/BMBLDOBJ fails build AND releases BMBLDLK!
h_diag = run_driver('__RETURN_HANDLER__',
                    existing_objs=bm_srcs + ['BMSUITE/BMPOOL:*PGM'],
                    existing_pgm_text={'BMSUITE/BMPOOL:*PGM': 'FOREIGN APP'},
                    simulate_diagnostic_only_strrexprc=True)
diag_cmds = []
def h_diag_track(cmd, q):
    diag_cmds.append(cmd)
    return h_diag(cmd, q)
b_rc7, b_out7 = RexxRunner(bmbuild_src, h_diag_track, lambda: 0).run('BMSUITE V3R2M0')
assert b_rc7 == 8 and any('FOREIGN BMPOOL *PGM COLLISION' in l for l in b_out7), b_out7
assert not any('CRTBNDC PGM(BMSUITE/BMPOOL)' in c for c in diag_cmds)
assert any('DLCOBJ OBJ((BMSUITE/BMBLDLK' in c for c in diag_cmds)
h_dltf = run_driver('__RETURN_HANDLER__',
                    existing_objs=bm_srcs + ['BMSUITE/BMPOOL:*PGM'],
                    existing_pgm_text={'BMSUITE/BMPOOL:*PGM': 'BMSUITE BMPOOL'})
dltf_cmds = []
def h_dltf_fail(cmd, q):
    dltf_cmds.append(cmd)
    if cmd.upper().startswith('DLTF FILE(QTEMP/BMBLDOBJ)'):
        return 'CPF2125', None
    return h_dltf(cmd, q)
b_rc8, b_out8 = RexxRunner(bmbuild_src, h_dltf_fail, lambda: 0).run('BMSUITE V3R2M0')
assert b_rc8 == 8 and any('DLTF QTEMP/BMBLDOBJ FAILED MSGID=CPF2125' in l for l in b_out8), b_out8
assert any('DLCOBJ OBJ((BMSUITE/BMBLDLK' in c for c in dltf_cmds)
# 7. R27-4: DLTOVR failure inside _VOBJ prevents QTEMP/BMBLDACK creation and fails build!
h_dovr = run_driver('__RETURN_HANDLER__',
                    existing_objs=bm_srcs + ['BMSUITE/BMPOOL:*PGM'],
                    existing_pgm_text={'BMSUITE/BMPOOL:*PGM': 'BMSUITE BMPOOL'},
                    fail_dltovr_stdin=True)
b_rc9, b_out9 = RexxRunner(bmbuild_src, h_dovr, lambda: 0).run('BMSUITE V3R2M0')
assert b_rc9 == 8 and 'BUILD STATUS=FAILED' in b_out9, b_out9
assert h_dovr('CHKOBJ OBJ(QTEMP/BMBLDACK) OBJTYPE(*DTAARA)', [])[0] == 'CPF9801'
# 8. R30-3 + R31-8: Reserved system libraries rejected BEFORE any build mutation!
for rlib in ('QGPL', 'QUSRSYS', 'QHTTPSVR'):
    h_res = run_driver('__RETURN_HANDLER__', existing_objs=[])
    res_cmds = []
    def h_res_track(cmd, q, _h=h_res, _c=res_cmds):
        _c.append(cmd)
        return _h(cmd, q)
    b_rcr, b_outr = RexxRunner(bmbuild_src, h_res_track, lambda: 0).run(f'{rlib} V3R2M0')
    assert b_rcr == 8 and any('RESERVED SYSTEM LIBRARY' in l for l in b_outr), b_outr
    assert not res_cmds, res_cmds

print("All Round 8 BMDRV.REX + BMBUILD.REX + BMREAD.REX + BMSTUB.C tests passed")
PY

# 5. Direct BMSTUB standalone checks (100-char DUMP_EXCH, fail-closed NEXT_SEQ, EXCH_OWNER, abort).
# (a) 100-char record through OP=DUMP_EXCH stays <= 82 chars per output line!
printf 'A%.0s' $(seq 1 100) > "$tmp/rec100.txt"
printf '\n' >> "$tmp/rec100.txt"
"$tmp/bmstub" OP=DUMP_EXCH EXCH_FILE=QTEMP/BMEXCH EXCH_MBR=R153012300 \
    EXCH_HOST_PATH="$tmp/rec100.txt" > "$tmp/dump100.out"
awk 'length($0) > 100 { exit 1 }' "$tmp/dump100.out"
grep -q '^C:' "$tmp/dump100.out"
grep -q '^E:' "$tmp/dump100.out"
grep -q '^BMREAD_EOF 1$' "$tmp/dump100.out"

# (b) NEXT_SEQ fails closed on empty, truncated, embedded-NUL, extra record, or malformed (leaves untouched!)
: > "$tmp/seq_empty.txt"
if "$tmp/bmstub" OP=NEXT_SEQ SEQ_FILE=BMSUITE/BMRUNSEQ SEQ_HOST_PATH="$tmp/seq_empty.txt" 2>/dev/null; then
    echo "expected NEXT_SEQ to fail closed on empty counter" >&2
    exit 1
fi
printf '0000000\n' > "$tmp/seq_short.txt"
cp "$tmp/seq_short.txt" "$tmp/seq_short.exp"
if "$tmp/bmstub" OP=NEXT_SEQ SEQ_FILE=BMSUITE/BMRUNSEQ SEQ_HOST_PATH="$tmp/seq_short.txt" 2>/dev/null; then
    echo "expected NEXT_SEQ to fail closed on truncated 7-digit counter" >&2
    exit 1
fi
cmp "$tmp/seq_short.exp" "$tmp/seq_short.txt"
printf '0\n' > "$tmp/seq_one.txt"
cp "$tmp/seq_one.txt" "$tmp/seq_one.exp"
if "$tmp/bmstub" OP=NEXT_SEQ SEQ_FILE=BMSUITE/BMRUNSEQ SEQ_HOST_PATH="$tmp/seq_one.txt" 2>/dev/null; then
    echo "expected NEXT_SEQ to fail closed on single-digit '0' counter" >&2
    exit 1
fi
cmp "$tmp/seq_one.exp" "$tmp/seq_one.txt"
printf '0000000005\0junk\n' > "$tmp/seq_nul.bin"
cp "$tmp/seq_nul.bin" "$tmp/seq_nul.exp"
if "$tmp/bmstub" OP=NEXT_SEQ SEQ_FILE=BMSUITE/BMRUNSEQ SEQ_HOST_PATH="$tmp/seq_nul.bin" 2>/dev/null; then
    echo "expected NEXT_SEQ to fail closed on embedded-NUL malformed counter" >&2
    exit 1
fi
cmp "$tmp/seq_nul.exp" "$tmp/seq_nul.bin"
printf '0000000005\n0000000006\n' > "$tmp/seq_extra.txt"
cp "$tmp/seq_extra.txt" "$tmp/seq_extra.exp"
if "$tmp/bmstub" OP=NEXT_SEQ SEQ_FILE=BMSUITE/BMRUNSEQ SEQ_HOST_PATH="$tmp/seq_extra.txt" 2>/dev/null; then
    echo "expected NEXT_SEQ to fail closed on extra record in counter member" >&2
    exit 1
fi
cmp "$tmp/seq_extra.exp" "$tmp/seq_extra.txt"
printf 'GARBAGE\n' > "$tmp/seq_bad.txt"
if "$tmp/bmstub" OP=NEXT_SEQ SEQ_FILE=BMSUITE/BMRUNSEQ SEQ_HOST_PATH="$tmp/seq_bad.txt" 2>/dev/null; then
    echo "expected NEXT_SEQ to fail closed on malformed counter" >&2
    exit 1
fi
# INIT_SEQ preserves already-committed counter
printf '0000000005\n' > "$tmp/seq_keep.txt"
"$tmp/bmstub" OP=INIT_SEQ SEQ_FILE=BMSUITE/BMRUNSEQ SEQ_HOST_PATH="$tmp/seq_keep.txt"
grep -q '^0000000005$' "$tmp/seq_keep.txt"
# Consecutive NEXT_SEQ updates preserve CRLF and space-padded record tails!
printf '0000000005\r\n' > "$tmp/seq_crlf.txt"
"$tmp/bmstub" OP=NEXT_SEQ SEQ_FILE=BMSUITE/BMRUNSEQ SEQ_HOST_PATH="$tmp/seq_crlf.txt" | grep -q '^NEXT_SEQ=6$'
"$tmp/bmstub" OP=NEXT_SEQ SEQ_FILE=BMSUITE/BMRUNSEQ SEQ_HOST_PATH="$tmp/seq_crlf.txt" | grep -q '^NEXT_SEQ=7$'
printf '0000000007\r\n' > "$tmp/seq_crlf.exp"
cmp "$tmp/seq_crlf.exp" "$tmp/seq_crlf.txt"
printf '0000000005    \n' > "$tmp/seq_pad.txt"
"$tmp/bmstub" OP=NEXT_SEQ SEQ_FILE=BMSUITE/BMRUNSEQ SEQ_HOST_PATH="$tmp/seq_pad.txt" | grep -q '^NEXT_SEQ=6$'
"$tmp/bmstub" OP=NEXT_SEQ SEQ_FILE=BMSUITE/BMRUNSEQ SEQ_HOST_PATH="$tmp/seq_pad.txt" | grep -q '^NEXT_SEQ=7$'
printf '0000000007    \n' > "$tmp/seq_pad.exp"
cmp "$tmp/seq_pad.exp" "$tmp/seq_pad.txt"

# (c) Positive EXCH_OWNER enforcement + abort on closed stdout
: > "$tmp/empty_unowned.txt"
if "$tmp/bmstub" RUN_ID=MY_RUN_1 WORKLOAD=STUB SEED=1 BUDGET_SEC=60 \
    EXCH_FILE=QTEMP/BMEXCH EXCH_MBR=R153012300 \
    EXCH_HOST_PATH="$tmp/empty_unowned.txt" 2>/dev/null; then
    echo "expected BMSTUB to reject empty member without EXCH_OWNER" >&2
    exit 1
fi
abort_rc=0
(ulimit -c 0 2>/dev/null || :; \
    "$tmp/bmstub" RUN_ID=TEST_1 WORKLOAD=STUB SEED=1 BUDGET_SEC=60 >&-) \
    2>/dev/null || abort_rc=$?
if [ "$abort_rc" -le 128 ]; then
    echo "expected BMSTUB to abort via signal on closed stdout (got rc=$abort_rc)" >&2
    exit 1
fi

echo 'Portable suite REXX driver tests passed (live OS/400 target execution separate)'
