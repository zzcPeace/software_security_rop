#!/usr/bin/env python3
"""Prepare local-runtime copies of the original classroom ELF files."""

import hashlib
import io
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

from elftools.elf.elffile import ELFFile

ROOT = Path(__file__).resolve().parents[1]
LIB32 = ROOT / "environment/sysroot/usr/lib32"
LIB64 = ROOT / "environment/runtime64-glibc223/lib/x86_64-linux-gnu"
CASES = (
    ("01_ret2text", "ret2text", LIB32),
    ("02_ret2libc1", "ret2libc1", LIB32),
    ("03_ret2shellcode", "ret2shellcode", LIB32),
    ("04_ret2libc2", "ret2libc2", LIB32),
    ("05_ret2syscall", "rop", None),
    ("ret2csu_level5", "level5", LIB64),
)
ORIGINAL_FILES = (
    "classroom/01_ret2text/src/ret2text",
    "classroom/01_ret2text/src/ret2text.c",
    "classroom/02_ret2libc1/src/ret2libc1",
    "classroom/02_ret2libc1/src/ret2libc1.c",
    "classroom/03_ret2shellcode/src/ret2shellcode",
    "classroom/03_ret2shellcode/src/ret2shellcode.c",
    "classroom/04_ret2libc2/src/ret2libc2",
    "classroom/04_ret2libc2/src/ret2libc.c",
    "classroom/05_ret2syscall/src/rop",
    "classroom/05_ret2syscall/src/rop.c",
    "classroom/ret2csu_level5/src/level5",
    "classroom/ret2csu_level5/src/level5.c",
    "classroom/ret2csu_level5/src/libc.so.6",
)
KEPT_SECTIONS = (
    ".init", ".text", ".fini", ".plt", ".plt.got", ".plt.sec",
    ".got", ".got.plt", ".rodata", ".data", ".bss",
)


def sha256(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def source_state():
    state = {}
    for relative_path in ORIGINAL_FILES:
        path = ROOT / relative_path
        if not path.is_file():
            raise FileNotFoundError(f"Missing original classroom file: {path}")
        digest = sha256(path)
        stat = path.stat()
        state[relative_path] = {
            "sha256": digest, "size": stat.st_size,
            "mode": stat.st_mode, "mtime_ns": stat.st_mtime_ns,
        }
    return state

def elf_identity(path):
    elf = ELFFile(io.BytesIO(path.read_bytes()))
    sections = {}
    for name in KEPT_SECTIONS:
        section = elf.get_section_by_name(name)
        if section is not None:
            sections[name] = {
                "address": int(section["sh_addr"]),
                "size": int(section["sh_size"]),
                "flags": int(section["sh_flags"]),
                "sha256": hashlib.sha256(section.data()).hexdigest(),
            }
    stack = [int(s["p_flags"]) for s in elf.iter_segments()
             if s["p_type"] == "PT_GNU_STACK"]
    relro = any(s["p_type"] == "PT_GNU_RELRO" for s in elf.iter_segments())
    return {
        "bits": elf.elfclass, "machine": elf["e_machine"],
        "type": elf["e_type"], "entry": int(elf["e_entry"]),
        "stack_flags": stack, "relro_present": relro, "sections": sections,
    }


def interpreter(library):
    return library / ("ld-linux.so.2" if library == LIB32 else "ld-linux-x86-64.so.2")


def main():
    before = source_state()
    if (LIB64 / "libc.so.6").read_bytes() != (
        ROOT / "classroom/ret2csu_level5/src/libc.so.6"
    ).read_bytes():
        raise RuntimeError("The level5 runtime libc does not match the supplied libc")
    patcher = ROOT / "environment/bin/patchelf"
    for folder, name, library in CASES:
        source = ROOT / "classroom" / folder / "src" / name
        target = ROOT / "classroom" / folder / "build" / name
        target.parent.mkdir(parents=True, exist_ok=True)
        # Patch a new temporary copy; never patch src/ or an incomplete output.
        with tempfile.TemporaryDirectory(prefix=".prepare-", dir=target.parent) as tmp:
            staged = Path(tmp) / name
            shutil.copyfile(source, staged)
            staged.chmod(0o755)
            if library is not None:
                loader = interpreter(library)
                if not loader.is_file() or not (library / "libc.so.6").is_file():
                    raise RuntimeError(f"Missing runtime in {library}")
                subprocess.run([
                    str(patcher), "--set-interpreter", str(loader),
                    "--set-rpath", str(library), str(staged),
                ], check=True)
            identity = elf_identity(source)
            if elf_identity(staged) != identity:
                raise RuntimeError(f"ELF code/data addresses or protections changed: {name}")
            changed = not target.exists() or sha256(staged) != sha256(target)
            if changed:
                os.replace(staged, target)
            else:
                target.chmod(0o755)
            if elf_identity(target) != identity:
                raise RuntimeError(f"Read-back verification failed: {target}")
            print(f"{'PREPARED' if changed else 'UNCHANGED'} {target.relative_to(ROOT)}")
    if source_state() != before:
        raise RuntimeError("Original file contents or metadata changed during preparation")
    print("PASS: 6 runnable copies; all 13 original files and metadata unchanged")


if __name__ == "__main__":
    main()
