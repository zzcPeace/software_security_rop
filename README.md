# 实验 2A：Linux 栈溢出与 ROP 复现指南

代码仓库：[software_security_rop](https://github.com/zzcPeace/software_security_rop)

本实验从程序正常运行开始，逐步完成 ELF 与源码分析、GDB 栈帧观察，以及六种控制流利用。五道基础题分别演示 ret2text、ret2libc1、ret2shellcode、ret2libc2 和 ret2syscall；中级题 level5 演示 ret2csu。

| 题目 | 主要观察内容 | 利用成功的判据 |
| --- | --- | --- |
| `01_ret2text` | 返回到程序已有的 `secure` 函数 | shell 输出 `RET2TEXT_OK` |
| `02_ret2libc1` | 调用 `system` 并使用程序中的 `/bin/sh` 字符串 | shell 输出 `RET2LIBC1_OK` |
| `03_ret2shellcode` | 将输入复制到全局缓冲区并转入 shellcode | 兼容模式下 shell 输出 `RET2SHELLCODE_OK` |
| `04_ret2libc2` | 先用 `gets` 写入全局区，再调用 `system` | shell 输出 `RET2LIBC2_OK` |
| `05_ret2syscall` | 通过 i386 寄存器和 `int 0x80` 调用 `execve` | shell 输出 `RET2SYSCALL_OK` |
| `ret2csu_level5` | 用 CSU 指令片段依次调用 `read` 和 `write` | 程序回显 `CSU_OK!` 及换行；此结果验证调用链，不代表获得 shell 或 flag |

## 1. 获取项目并准备环境

复现环境为 Ubuntu 24.04 x86-64，需要 Python 3.12、可用的 `venv` 模块、`/usr/bin/setarch`，以及内核对 i386 ELF 的执行支持。初始化时需要网络访问以安装 Python 依赖。若 Python 3.12 缺少 `ensurepip`，初始化脚本会尝试用另一套带 pip 的 Python 为虚拟环境安装 pip；如果找不到这样的解释器，可安装 `python3.12-venv`，或通过 `PIP_BOOTSTRAP_PYTHON` 指定带 pip 的 Python。

```bash
git clone https://github.com/zzcPeace/software_security_rop.git
cd software_security_rop
```

首次准备环境时，单独运行初始化脚本。等待脚本结束并确认出现 `PASS: 6 runnable copies; all 13 original files and metadata unchanged` 后，再继续下面的环境激活步骤。如果初始化报错，先处理错误，不要继续执行后续命令。不要将初始化命令和后续命令一次性粘贴运行。

```bash
bash environment/bootstrap.sh
```

初始化完成后，项目内的 32 位题目使用配套的 i386 加载器和 glibc 2.39；level5 使用题目配套的 glibc 2.23。各题的 C 源码和原始 ELF 位于对应目录的 `src/` 中，可先阅读源码，再分析实际运行的程序。

## 2. 检查环境与 ELF

在项目根目录启用实验环境，并确认 Python 依赖：

```bash
source environment/activate.sh
python --version
python -c 'import sys; print(sys.executable)'
python -m pip check
gdb --version
```

`environment/run.sh` 可为单条命令启用相同环境。先检查 ret2text 的文件类型、保护属性、`main` 反汇编和普通输入：

```bash
./environment/run.sh file classroom/01_ret2text/build/ret2text
./environment/run.sh checksec --file=classroom/01_ret2text/build/ret2text
./environment/run.sh objdump -d -M intel --disassemble=main \
  classroom/01_ret2text/build/ret2text
printf 'hello\n' | ./environment/run.sh \
  classroom/01_ret2text/build/ret2text
```

阅读 `classroom/01_ret2text/src/ret2text.c`，将输入函数、局部数组、函数返回路径与反汇编对应起来。其余题目也按相同顺序操作：先读对应 `src/*.c`，再运行 `file`、`checksec` 和 `objdump` 检查目标 ELF。重点记录架构、动态或静态链接方式、Canary、PIE、NX 和 RELRO。

## 3. 运行六个题目并观察正常输入

先用短输入建立正常运行基线。以下命令分别启动六个目标；程序等待输入时可键入 `hello` 并回车：

```bash
./environment/run.sh classroom/01_ret2text/build/ret2text
./environment/run.sh classroom/02_ret2libc1/build/ret2libc1
./environment/run.sh classroom/03_ret2shellcode/build/ret2shellcode
./environment/run.sh classroom/04_ret2libc2/build/ret2libc2
./environment/run.sh classroom/05_ret2syscall/build/rop
./environment/run.sh classroom/ret2csu_level5/build/level5
```

五个 i386 题目通过 `gets` 读入字符串：行末换行被丢弃，缓冲区末尾由函数补写 NUL。level5 使用 `read(0, buf, 512)`：它保留输入中的换行，也不自动补写 NUL。用 GDB 比较调用前后的缓冲区，可以直接看到这一区别。

## 4. 用 GDB 检查栈帧和返回地址

以 ret2text 为例，在程序入口观察寄存器和栈：

```bash
./environment/run.sh env LC_ALL=C.UTF-8 DEBUGINFOD_URLS= \
  gdb -nx classroom/01_ret2text/build/ret2text
```

在 GDB 中输入：

```gdb
set disable-randomization off
break main
run
info registers eip esp ebp
x/24wx $esp
continue
```

程序等待输入时键入 `hello`。测量缓冲区起点至返回地址槽的距离时，在输入函数调用处断下。ret2text 的调用指令地址为 `0x080486ae`：

```gdb
break *0x080486ae
run
set $inputbuf = (unsigned char *)*(unsigned int *)$esp
set $return_slot = (unsigned char *)($ebp+4)
p/d $return_slot - $inputbuf
x/6bx $inputbuf
nexti
```

`nexti` 执行输入函数并等待输入；此时键入 `hello` 并回车，再运行 `x/6bx $inputbuf` 查看结果。五个 i386 目标实测距离均为 112 字节；level5 的缓冲区到返回地址槽距离为 136 字节。其他题目的断点地址和 64 位寄存器观察命令见实验报告相应章节。ASLR 保持开启时，栈和共享库的绝对地址可能因进程而变化。

## 5. 构造并运行利用链

完成源码、反汇编和栈帧观察后，从项目根目录运行对应脚本：

```bash
./environment/run.sh python classroom/01_ret2text/exploit.py
./environment/run.sh python classroom/02_ret2libc1/exploit.py
./environment/run.sh python classroom/03_ret2shellcode/exploit.py
./environment/run.sh python classroom/04_ret2libc2/exploit.py
./environment/run.sh python classroom/05_ret2syscall/exploit.py
./environment/run.sh python classroom/ret2csu_level5/exploit.py
```

也可以依次复现全部题目：

```bash
./classroom/run_all_exploits.sh
```

该脚本依次运行六题，并将完整终端输出写入 `classroom/exploit-results/latest.log`；每次运行都会覆盖该日志。

解释每条利用链时，应将填充长度、覆盖的返回地址、ROP 参数和程序输出逐项对应：

- ret2text 将返回地址改为 `secure`，并处理题目中的随机数比较。
- ret2libc1 调用 `system`，参数指向程序内的 `/bin/sh` 字符串。
- ret2shellcode 将 shellcode 放入全局 `buf2`，再把返回地址指向该区域。脚本通过 `READ_IMPLIES_EXEC` 兼容入口运行：默认模式下 `buf2` 页面为 `rw-p`，没有执行权限；兼容模式下页面为 `rwxp`。因此成功结果只适用于兼容模式，不表示绕过默认 NX。
- ret2libc2 先调用 `gets(buf2)` 写入 `/bin/sh`，再调用 `system(buf2)`。
- ret2syscall 设置 i386 `execve` 所需寄存器，最后执行 `int 0x80`。
- ret2csu 利用 CSU 片段完成 `read(0, .bss, 8)` 和 `write(1, .bss, 8)`。脚本发送 `CSU_OK!` 加换行，目标回显八个字节；该判据只确认两段调用链执行。

## 6. 题目来源

原题文件来自 `ctf-wiki/ctf-challenges` 的提交 `18d67d158d0729fca20597723c763f475f7968cd`。ROP 概念与题目背景可参阅 [CTF Wiki 基础 ROP](https://ctf-wiki.org/pwn/linux/user-mode/stackoverflow/x86/basic-rop/) 和 [CTF Wiki 中级 ROP](https://ctf-wiki.org/pwn/linux/user-mode/stackoverflow/x86/medium-rop/)。详细实验步骤、GDB 观察和截图见单独提交的实验报告。
