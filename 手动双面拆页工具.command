#!/bin/zsh
# Mac 单面打印机 · 手动双面防重张拆页小工具（双击启动器）

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
SWIFT_TOOL="$SCRIPT_DIR/manual-duplex.swift"

clear
echo "================================================================"
echo "  Mac 手动双面防重张拆页工具 (1合一 / 2合一 / 4合一 · 纯矢量)"
echo "================================================================"
echo ""
echo "请选择模式："
echo "  [1] 拆分 PDF 用于手动双面打印（默认）"
echo "  [2] 生成 2 张「双面方向测试页」（新打印机校准方向用）"
echo ""
printf "请输入 1 或 2（直接回车选 1）："
read -r MODE
MODE=${MODE:-1}

if [[ "$MODE" == "2" ]]; then
  OUT_TEST="$HOME/Downloads/双面方向测试页"
  swift "$SWIFT_TOOL" --test "$OUT_TEST"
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
printf "👉 每批最多几张纸？（防喷墨机粘纸重张，建议 8–10）[默认 8]："
read -r SHEETS
SHEETS=${SHEETS:-8}

echo ""
printf "👉 精准页码范围？（如 32-35 用于局部补打；直接回车拆全部页）："
read -r RANGE

ARGS=("$PDF_PATH" "--nup" "$NUP" "--sheets" "$SHEETS")
if [[ -n "$RANGE" ]]; then
  ARGS+=("--range" "$RANGE")
fi

echo ""
swift "$SWIFT_TOOL" "${ARGS[@]}"

echo ""
printf "按回车键退出..."
read -r
