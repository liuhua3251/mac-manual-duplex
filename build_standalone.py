#!/usr/bin/env python3
"""Build the self-contained double-click launcher (手动双面拆页工具.command).

The launcher embeds manual-duplex.swift, so the single .command file works
anywhere (Desktop, USB stick, ...) without the .swift file next to it.

Usage:  python3 build_standalone.py [output_path]
"""
import os
import stat
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
SWIFT_PATH = os.path.join(HERE, "manual-duplex.swift")
DEFAULT_OUT = os.path.join(HERE, "手动双面拆页工具.command")

TEMPLATE = r'''#!/bin/zsh
# Mac 单面打印机 · 手动双面防重张拆页小工具（单文件独立版，放桌面/任意位置双击即用）
# 由 build_standalone.py 自动生成，请勿直接修改；改 manual-duplex.swift 后重新构建即可。

clear
echo "================================================================"
echo "  Mac 手动双面防重张拆页工具 (1合一 / 2合一 / 4合一 · 纯矢量 · 自动识别横竖页)"
echo "================================================================"
echo ""
echo "请选择模式："
echo "  [1] 拆分 PDF 用于手动双面打印（默认）"
echo "  [2] 生成 2 张「双面方向测试页」（新打印机校准方向用）"
echo ""
printf "请输入 1 或 2（直接回车选 1）："
read -r MODE
MODE=${MODE:-1}

run_swift() {
  swift - "$@" << 'SWIFT_EOF'
__SWIFT_CODE__
SWIFT_EOF
}

if [[ "$MODE" == "2" ]]; then
  OUT_TEST="$HOME/Desktop/双面方向测试页"
  run_swift --test "$OUT_TEST"
  open "$OUT_TEST"
  echo ""
  printf "按回车键退出..."
  read -r
  exit 0
fi

echo ""
echo "👉 请直接把要打印的 PDF 拖进这个窗口，然后按回车："
read -r RAW_PATH
PDF_PATH=$(eval echo "$RAW_PATH" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')

if [[ ! -f "$PDF_PATH" ]]; then
  echo "❌ 找不到文件：$PDF_PATH"
  printf "按回车键退出..."
  read -r
  exit 1
fi

echo ""
printf "👉 每面排几页？输入 1（原版）/ 2（2合一省一半纸）/ 4（4合一极速）[默认 1]："
read -r NUP
NUP=${NUP:-1}

echo ""
printf "👉 页面方向？auto（自动识别，推荐）/ portrait（竖）/ landscape（横）[默认 auto]："
read -r ORIENT
ORIENT=${ORIENT:-auto}

echo ""
printf "👉 每批最多几张纸？（防喷墨机粘纸重张，建议 8–10）[默认 8]："
read -r SHEETS
SHEETS=${SHEETS:-8}

echo ""
printf "👉 精准页码范围？（如 32-35 用于局部补打；直接回车拆全部页）："
read -r RANGE

ARGS=("$PDF_PATH" "--nup" "$NUP" "--orient" "$ORIENT" "--sheets" "$SHEETS")
if [[ -n "$RANGE" ]]; then
  ARGS+=("--range" "$RANGE")
fi

echo ""
run_swift "${ARGS[@]}"

echo ""
printf "按回车键退出..."
read -r
'''


def main() -> None:
    out = sys.argv[1] if len(sys.argv) > 1 else DEFAULT_OUT
    with open(SWIFT_PATH, encoding="utf-8") as f:
        code = f.read()
    if code.startswith("#!"):
        code = code.split("\n", 1)[1]
    with open(out, "w", encoding="utf-8") as f:
        f.write(TEMPLATE.replace("__SWIFT_CODE__", code.rstrip("\n")))
    os.chmod(out, os.stat(out).st_mode | stat.S_IXUSR | stat.S_IXGRP | stat.S_IXOTH)
    print("built:", out)


if __name__ == "__main__":
    main()
