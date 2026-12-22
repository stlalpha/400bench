#!/bin/sh
# Host-side static and C89 build checks for the portable suite.
# Live OS/400 execution (STRREXPRC / CRTBNDC / CALL on target hardware) is
# verified separately on the target machine and is not run by this script.
set -eu

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

required='suite/README.md
suite/c/BMHELLO.C
suite/rexx/BMBUILD.REX
suite/rexx/BMRUN.REX
suite/config/compiler-options.txt
diagnostics/suite/v3r2-live-transcript.txt'

printf '%s\n' "$required" | while IFS= read -r path; do
    test -f "$path" || {
        echo "missing portable suite source: $path" >&2
        exit 1
    }
done

# 1. Host C89 compilation, output verification, and failure-path verification.
${CC:-cc} -x c -std=c89 -Wall -Wextra -Werror -pedantic \
    -o "$tmp/bmhello" suite/c/BMHELLO.C
"$tmp/bmhello" > "$tmp/worker.out"
cat > "$tmp/expected.out" <<'EOF'
BENCH_VER=1.0
WORKER=BMHELLO
WORKER_STATUS=READY
EOF
cmp "$tmp/expected.out" "$tmp/worker.out"

# Verify BMHELLO flushes/checks stdout and aborts via signal on output failure.
# (Live OS/400 CALL escape-message propagation is qualified separately on target.)
grep -q 'fflush(stdout)' suite/c/BMHELLO.C
grep -q 'ferror(stdout)' suite/c/BMHELLO.C
grep -q 'abort();' suite/c/BMHELLO.C
abort_rc=0
(ulimit -c 0 2>/dev/null || :; "$tmp/bmhello" >&-) 2>/dev/null || abort_rc=$?
if [ "$abort_rc" -le 128 ]; then
    echo "expected BMHELLO to abort via signal on closed stdout (got rc=$abort_rc)" >&2
    exit 1
fi

# 2. Source members must fit QCSRC/QREXSRC width and use EBCDIC-invariant REXX.
awk '
  /\t/ { print FILENAME ":" FNR ": tab in portable source"; bad=1 }
  length($0) > 100 {
    print FILENAME ":" FNR ": exceeds portable source width"; bad=1
  }
  END { exit bad }
' suite/c/BMHELLO.C suite/rexx/BMBUILD.REX suite/rexx/BMRUN.REX

awk '
  /[][\\|$#@{}!^~`]/ {
    print FILENAME ":" FNR ": CCSID-variant character in REXX"; bad=1
  }
  /exit[[:space:]]+rc([^0-9A-Za-z_]|$)/ {
    print FILENAME ":" FNR ": non-numeric exit rc in REXX"; bad=1
  }
  END { exit bad }
' suite/rexx/BMBUILD.REX suite/rexx/BMRUN.REX

# 3. Static checks for argument stripping, extra-arg rejection, and validation.
for script in suite/rexx/BMBUILD.REX suite/rexx/BMRUN.REX; do
    grep -q 'lib = strip(lib)' "$script"
    grep -q 'extra = strip(extra)' "$script"
    grep -q "if extra <> '' then do" "$script"
    grep -q 'UNEXPECTED ARGUMENTS' "$script"
    grep -q "validfirst = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ'" "$script"
    grep -q "validname = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_'" "$script"
    grep -q 'if validlib = 0 then do' "$script"
    grep -q 'INVALID LIBRARY' "$script"
done
grep -q 'parse upper arg lib release extra' suite/rexx/BMBUILD.REX
grep -q 'release = strip(release)' suite/rexx/BMBUILD.REX
grep -q 'parse upper arg lib extra' suite/rexx/BMRUN.REX

# 4. Static control-flow and failure-guard checks for BMBUILD.REX.
# Proves: source member check -> stale *PGM cleanup -> CRTBNDC + rc guard ->
# post-build CHKOBJ + rc guard -> BUILD STATUS=SUCCESS, all with numeric exit 8.
awk '
  /CHKOBJ OBJ\(.*QCSRC\) OBJTYPE\(\*FILE\) MBR\(BMHELLO\)/ {
    src_chk = NR; state = "src_chk"
  }
  /CHKOBJ OBJ\(.*BMHELLO\) OBJTYPE\(\*PGM\)/ {
    if (!compile) {
      pre_chk = NR; state = "pre_chk"
    } else {
      post_chk = NR; state = "post_chk"
    }
  }
  /DLTPGM PGM\(.*BMHELLO\)/ && state == "pre_chk" {
    dlt = NR; state = "dlt"
  }
  /rc <> .CPF9801./ && state == "dlt_done" {
    notfound_guard = NR; state = "notfound_guard"
  }
  /CRTBNDC PGM\(.*BMHELLO\)/ {
    compile = NR; state = "compile"
  }
  /address command cmd/ && state == "compile" {
    compile_exec = NR; state = "compile_exec"
  }
  /if rc <> 0 then do/ {
    if (state == "src_chk") { src_guard = NR; state = "src_guard" }
    else if (state == "dlt") { dlt_guard = NR; state = "dlt_guard" }
    else if (state == "compile_exec") { compile_guard = NR; state = "compile_guard" }
    else if (state == "post_chk") { post_guard = NR; state = "post_guard" }
  }
  /BUILD STATUS=FAILED/ {
    if (state == "src_guard") src_fail = NR
    else if (state == "dlt_guard") dlt_fail = NR
    else if (state == "notfound_guard") notfound_fail = NR
    else if (state == "compile_guard") compile_fail = NR
    else if (state == "post_guard") post_fail = NR
  }
  /exit 8/ {
    if (state == "src_guard" && src_fail) { src_exit = NR; state = "src_done" }
    else if (state == "dlt_guard" && dlt_fail) { dlt_exit = NR; state = "dlt_done" }
    else if (state == "notfound_guard" && notfound_fail) { notfound_exit = NR; state = "pre_done" }
    else if (state == "compile_guard" && compile_fail) { compile_exit = NR; state = "compile_done" }
    else if (state == "post_guard" && post_fail) { post_exit = NR; state = "post_done" }
  }
  /BUILD STATUS=SUCCESS/ { success = NR }
  END {
    ok = (src_chk && src_guard && src_fail && src_exit) &&
         (pre_chk && dlt && dlt_guard && dlt_fail && dlt_exit) &&
         (notfound_guard && notfound_fail && notfound_exit) &&
         (compile && compile_exec && compile_guard && compile_fail && compile_exit) &&
         (post_chk && post_guard && post_fail && post_exit) &&
         (success &&
          src_exit < pre_chk &&
          dlt_exit < notfound_guard &&
          notfound_exit < compile &&
          compile_exit < post_chk &&
          post_exit < success)
    if (!ok) {
      print "BMBUILD.REX failed static guard/order verification" > "/dev/stderr"
      exit 1
    }
  }
' suite/rexx/BMBUILD.REX

# 5. Static control-flow and failure-guard checks for BMRUN.REX.
# Proves: pre-call CHKOBJ + rc guard -> CALL PGM + rc guard -> RUN STATUS=SUCCESS.
awk '
  /CHKOBJ OBJ\(.*BMHELLO\) OBJTYPE\(\*PGM\)/ {
    chk = NR; state = "chk"
  }
  /CALL PGM\(.*BMHELLO\)/ {
    call = NR; state = "call"
  }
  /if rc <> 0 then do/ {
    if (state == "chk") { chk_guard = NR; state = "chk_guard" }
    else if (state == "call") { call_guard = NR; state = "call_guard" }
  }
  /RUN STATUS=FAILED/ {
    if (state == "chk_guard") chk_fail = NR
    else if (state == "call_guard") call_fail = NR
  }
  /exit 8/ {
    if (state == "chk_guard" && chk_fail) { chk_exit = NR; state = "chk_done" }
    else if (state == "call_guard" && call_fail) { call_exit = NR; state = "call_done" }
  }
  /RUN STATUS=SUCCESS/ { success = NR }
  END {
    ok = (chk && chk_guard && chk_fail && chk_exit) &&
         (call && call_guard && call_fail && call_exit) &&
         (success && chk_exit < call && call_exit < success)
    if (!ok) {
      print "BMRUN.REX failed static guard/order verification" > "/dev/stderr"
      exit 1
    }
  }
' suite/rexx/BMRUN.REX

# 6. Build profile matrix alignment, per-release OPTIMIZE guard, and provenance.
sed -n "s/^  when release = '\([^']*\)' then opts = '\([^']*\)'$/\1|\2/p" \
    suite/rexx/BMBUILD.REX > "$tmp/rexx-options.txt"
awk -F'|' '{ print $1 "|" $4 }' suite/config/compiler-options.txt | \
    sed '/^# /d' > "$tmp/matrix-options.txt"
cmp "$tmp/matrix-options.txt" "$tmp/rexx-options.txt"
awk -F'|' '
  /^# / { next }
  NF != 4 {
    print "malformed compiler-options.txt line " NR > "/dev/stderr"
    bad = 1
    next
  }
  $1 == "V5R2M0" {
    if ($4 != "OUTPUT(*PRINT) OPTIMIZE(20)") {
      print "V5R2M0 must use OPTIMIZE(20) in compiler-options.txt line " NR > "/dev/stderr"
      bad = 1
    }
    if (index($3, "provisional:") == 0 || index($3, "handover Sec.7") == 0) {
      print "unexpected V5R2M0 provisional provenance in compiler-options.txt line " NR > "/dev/stderr"
      bad = 1
    }
    next
  }
  $4 !~ /OPTIMIZE\(\*(NONE|BASIC|FULL)\)/ {
    print "non-symbolic OPTIMIZE option for pre-V5R1 release in compiler-options.txt line " NR > "/dev/stderr"
    bad = 1
  }
  $1 == "V3R2M0" {
    if ($4 != "OUTPUT(*PRINT) OPTIMIZE(*BASIC)" ||
        index($3, "live AS400SYS V3R2M0") == 0 ||
        index($3, "diagnostics/suite/v3r2-live-transcript.txt") == 0) {
      print "unexpected V3R2M0 evidence/options in compiler-options.txt line " NR > "/dev/stderr"
      bad = 1
    }
    next
  }
  index($3, "provisional:") == 0 || index($3, "handover Sec.7") == 0 {
    print "unexpected provisional provenance in compiler-options.txt line " NR > "/dev/stderr"
    bad = 1
  }
  END { exit bad }
' suite/config/compiler-options.txt
if grep -q 'EXTERNAL_UNVERIFIED' suite/config/compiler-options.txt suite/README.md; then
    echo 'found unverified external EXTERNAL_UNVERIFIED provenance label' >&2
    exit 1
fi
if grep -Eq 'C2M1601|CEE9901' suite/README.md suite/c/BMHELLO.C suite/rexx/BMRUN.REX; then
    echo 'found unverified speculative abort escape message ID' >&2
    exit 1
fi
if grep -Eq '5738-TC1|5763-TC1|CPYFRMTAP|CPYFRMDKT' suite/README.md; then
    echo 'found unsourced product-ID or tape/diskette transport claim in suite/README.md' >&2
    exit 1
fi

# 7. Validate checked-in live V3R2 evidence artifact (meaningful observed output).
transcript='diagnostics/suite/v3r2-live-transcript.txt'
grep -q '^System: AS400SYS$' "$transcript"
grep -q '^Target release: V3R2M0$' "$transcript"
grep -q 'suite/c/BMHELLO.C       -> BMSUITE/QCSRC(BMHELLO)' "$transcript"
grep -q 'suite/rexx/BMBUILD.REX  -> BMSUITE/QREXSRC(BMBUILD)' "$transcript"
grep -q 'suite/rexx/BMRUN.REX    -> BMSUITE/QREXSRC(BMRUN)' "$transcript"
grep -q 'BUILD OBJECT=BMSUITE/BMHELLO TYPE=\*PGM' "$transcript"
grep -q 'BUILD RELEASE=V3R2M0' "$transcript"
grep -q 'BUILD STATUS=SUCCESS' "$transcript"
grep -q 'BENCH_VER=1.0' "$transcript"
grep -q 'WORKER=BMHELLO' "$transcript"
grep -q 'WORKER_STATUS=READY' "$transcript"
grep -q 'RUN OBJECT=BMSUITE/BMHELLO' "$transcript"
grep -q 'RUN STATUS=SUCCESS' "$transcript"
grep -q '\*NONE, \*BASIC, \*FULL' "$transcript"
grep -q 'not valid for parameter OPTIMIZE\.' "$transcript"
grep -q 'BMSUITE BUILD ERROR: UNSUPPORTED RELEASE V9R9M0' "$transcript"
grep -q 'BUILD STATUS=FAILED' "$transcript"
grep -q 'CPF7CFF' "$transcript"
grep -q 'Message type.*Diagnostic' "$transcript"
grep -q 'REXX procedure BMBUILD ended; return code 8\.' "$transcript"
grep -q "PARM('NOEXIST')" "$transcript"
grep -q 'RUN STATUS=FAILED' "$transcript"
grep -q 'MISSING BMFAIL/QCSRC(BMHELLO)' "$transcript"

# 8. Documentation completeness checks (evidence citation, CCSID, FTP/SEU, CPF7CFF).
grep -q 'UNSUPPORTED RELEASE' suite/rexx/BMBUILD.REX
grep -q 'diagnostics/suite/v3r2-live-transcript.txt' suite/README.md
grep -q 'OUTPUT(\*PRINT) OPTIMIZE(\*BASIC)' suite/README.md
grep -q 'CRTSRCPF FILE(BMSUITE/QCSRC) RCDLEN(112) CCSID(37)' suite/README.md
grep -q 'CRTSRCPF FILE(BMSUITE/QREXSRC) RCDLEN(112) CCSID(37)' suite/README.md
grep -q 'quote site namefmt 0' suite/README.md
grep -q 'quote site namefmt 1' suite/README.md
grep -q 'STRSEU' suite/README.md
grep -q 'CPF7CFF' suite/README.md
grep -q 'REXX `SAY`' suite/README.md
grep -q 'C `stdout`' suite/README.md
grep -q 'abort()' suite/README.md
grep -q 'suite/README.md' README.md

echo 'Portable suite host build/static checks passed (live OS/400 target execution separate)'
