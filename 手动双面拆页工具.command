#!/bin/zsh
# Mac 单面打印机 · 手动双面防重张拆页小工具（双击启动器）

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
SWIFT_TOOL="$SCRIPT_DIR/manual-duplex.swift"

pause_and_exit() {
  local code="${1:-0}"
  echo ""
  printf "按回车键退出..."
  read -r || true
  exit "$code"
}

[[ -t 1 ]] && clear
echo "================================================================"
echo "  Mac 手动双面防重张拆页工具 (1合一 / 2合一 / 4合一 · 纯矢量)"
echo "================================================================"
echo ""

if ! command -v swift >/dev/null 2>&1 || ! xcrun --find swift >/dev/null 2>&1; then
  echo "❌ 未检测到 Swift 编译环境（Xcode Command Line Tools）。"
  echo "👉 正在尝试触发安装，或在终端手动执行："
  echo "   xcode-select --install"
  xcode-select --install >/dev/null 2>&1 || true
  echo "安装完成后，请重新双击本工具。"
  pause_and_exit 1
fi

CACHE_DIR="$HOME/Library/Caches/mac-manual-duplex"
BIN="$CACHE_DIR/manual-duplex"
RUN=()
if [[ ! -x "$BIN" || "$SWIFT_TOOL" -nt "$BIN" ]]; then
  echo "首次运行（或脚本已更新），正在编译，约需十几秒…"
  if mkdir -p "$CACHE_DIR" && swiftc -O "$SWIFT_TOOL" -o "$BIN"; then
    RUN=("$BIN")
  else
    echo "⚠️ 预编译失败，改用 swift 直接运行…"
    RUN=(swift "$SWIFT_TOOL")
  fi
  echo ""
else
  RUN=("$BIN")
fi

echo "请选择模式："
echo "  [1] 拆分 PDF 用于手动双面打印（默认）"
echo "  [2] 生成 2 张「双面方向测试页」（新打印机校准方向用）"
echo ""
printf "请输入 1 或 2（直接回车选 1）："
read -r MODE || true
MODE="${MODE:-1}"

if [[ "$MODE" == "2" ]]; then
  OUT_TEST="$HOME/Downloads/双面方向测试页"
  echo ""
  if ! "${RUN[@]}" --test "$OUT_TEST" --reveal; then
    echo "❌ 处理失败"
    pause_and_exit 1
  fi
  pause_and_exit 0
fi

echo ""
PDF_PATH=""
while true; do
  echo "👉 请直接把要打印的 PDF 拖进这个窗口，然后按回车："
  if ! read -r RAW_PATH; then
    echo "❌ 未收到文件路径输入"
    pause_and_exit 1
  fi
  RAW_PATH="${RAW_PATH#"${RAW_PATH%%[![:space:]]*}"}"
  RAW_PATH="${RAW_PATH%"${RAW_PATH##*[![:space:]]}"}"
  PDF_PATH="${(Q)RAW_PATH}"
  if [[ -f "$PDF_PATH" ]]; then
    if [[ "${PDF_PATH:l}" != *.pdf ]]; then
      echo "⚠️ 提示：文件扩展名不是 .pdf，仍将尝试打开。"
    fi
    break
  fi
  echo "❌ 找不到文件：$PDF_PATH（请重新拖入有效文件）"
  echo ""
done

echo ""
while true; do
  printf "👉 每面排几页？输入 1（原版）/ 2（2合一省一半纸）/ 4（4合一极速）[默认 1]："
  if ! read -r NUP; then
    NUP=1
    break
  fi
  NUP="${NUP:-1}"
  if [[ "$NUP" == "1" || "$NUP" == "2" || "$NUP" == "4" ]]; then
    break
  fi
  echo "❌ 仅支持输入 1、2 或 4，请重新输入。"
done

echo ""
while true; do
  printf "👉 每批最多几张纸？（防喷墨机粘纸重张，建议 8–10）[默认 8]："
  if ! read -r SHEETS; then
    SHEETS=8
    break
  fi
  SHEETS="${SHEETS:-8}"
  if [[ "$SHEETS" =~ ^[1-9][0-9]*$ ]]; then
    break
  fi
  echo "❌ 请输入正整数（如 8），请重新输入。"
done

echo ""
printf "👉 精准页码范围？（如 32-35 用于局部补打；直接回车拆全部页）："
read -r RANGE || RANGE=""

ARGS=("$PDF_PATH" "--nup" "$NUP" "--sheets" "$SHEETS" "--reveal")
if [[ -n "$RANGE" ]]; then
  ARGS+=("--range" "$RANGE")
fi

echo ""
if ! "${RUN[@]}" "${ARGS[@]}"; then
  echo ""
  echo "❌ 处理失败"
  pause_and_exit 1
fi

pause_and_exit 0
