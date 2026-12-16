import re, sys, pathlib
root = pathlib.Path(sys.argv[1])
p = root / "src/runtime/asm_arm64.s"
s = p.read_text(encoding="utf-8")
replacement = """TEXT runtime\u00b7procyieldAsm(SB),NOSPLIT,$0-0
\tMOVWU\tcycles+0(FP), R0
\tCBZ\tR0, done
delay:
\tISB\t$15
\tSUBS\t$1, R0, R0
\tCBNZ\tR0, delay
done:
\tRET
"""
pattern = re.compile(r"TEXT runtime\u00b7procyieldAsm\(SB\),NOSPLIT,\$0-0\n.*?\ndone:\n\tRET\n", re.S)
s2, n = pattern.subn(replacement, s, count=1)
if n != 1:
    raise SystemExit("procyieldAsm block not found (n=%d)" % n)
p.write_text(s2, encoding="utf-8")
print("patched Go runtime procyieldAsm for iOS 12 (no CNTVCT/CNTFRQ_EL0)")
