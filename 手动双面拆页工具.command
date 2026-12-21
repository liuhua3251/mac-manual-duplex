#!/bin/zsh
# Mac 单面打印机 · 手动双面防重张拆页小工具（双击启动器）

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
SWIFT_TOOL="$SCRIPT_DIR/manual-duplex.swift"

if [[ -t 1 && -z "${NO_COLOR:-}" ]]; then
  B=$'\e[1m' D=$'\e[2m' C=$'\e[36m' G=$'\e[32m' Y=$'\e[33m' R=$'\e[31m' N=$'\e[0m'
else
  B="" D="" C="" G="" Y="" R="" N=""
fi

pause_and_exit() {
  local code="${1:-0}"
  echo ""
  printf "${D}按回车键退出...${N}"
  read -r || true
  exit "$code"
}

[[ -t 1 ]] && clear
echo "${C}╭─────────────────────────────╮${N}"
echo "${C}│${N}  ${B}🖨️  Mac 手动双面拆页工具${N}  ${C}│${N}"
echo "${C}╰─────────────────────────────╯${N}"
echo "  ${D}1/2/4 合一 · 纯矢量 · 防重张分批${N}"
echo ""

if ! command -v swift >/dev/null 2>&1 || ! xcrun --find swift >/dev/null 2>&1; then
  echo "${R}❌ 未检测到 Swift 编译环境（Xcode Command Line Tools）。${N}"
  echo "👉 正在尝试触发安装，或在终端手动执行："
  echo "   ${C}xcode-select --install${N}"
  xcode-select --install >/dev/null 2>&1 || true
  echo "安装完成后，请重新双击本工具。"
  pause_and_exit 1
fi

CACHE_DIR="$HOME/Library/Caches/mac-manual-duplex"
BIN="$CACHE_DIR/manual-duplex"
RUN=()
if [[ ! -x "$BIN" || "$SWIFT_TOOL" -nt "$BIN" ]]; then
  echo "${Y}首次运行（或脚本已更新），正在编译，约需十几秒…${N}"
  if mkdir -p "$CACHE_DIR" && swiftc -O "$SWIFT_TOOL" -o "$BIN"; then
    RUN=("$BIN")
  else
    echo "${Y}⚠️ 预编译失败，改用 swift 直接运行…${N}"
    RUN=(swift "$SWIFT_TOOL")
  fi
  echo ""
else
  RUN=("$BIN")
fi

echo "${C}[1/4]${N} ${B}选择模式${N}"
echo "  ${B}[1]${N} 拆分 PDF 用于手动双面打印 ${D}（默认）${N}"
echo "  ${B}[2]${N} 生成 2 张「双面方向测试页」${D}（新打印机校准方向用）${N}"
printf "请输入 1 或 2 ${D}（直接回车选 1）${N}："
read -r MODE || true
MODE="${MODE:-1}"

if [[ "$MODE" == "2" ]]; then
  OUT_TEST="$HOME/Downloads/双面方向测试页"
  echo ""
  if ! "${RUN[@]}" --test "$OUT_TEST" --reveal; then
    echo "${R}❌ 处理失败${N}"
    pause_and_exit 1
  fi
  pause_and_exit 0
fi

echo ""
echo "${C}[2/4]${N} ${B}拖入 PDF${N}"
PDF_PATH=""
while true; do
  echo "请直接把要打印的 PDF 拖进这个窗口，然后按回车："
  if ! read -r RAW_PATH; then
    echo "${R}❌ 未收到文件路径输入${N}"
    pause_and_exit 1
  fi
  RAW_PATH="${RAW_PATH#"${RAW_PATH%%[![:space:]]*}"}"
  RAW_PATH="${RAW_PATH%"${RAW_PATH##*[![:space:]]}"}"
  PDF_PATH="${(Q)RAW_PATH}"
  if [[ -f "$PDF_PATH" ]]; then
    if [[ "${PDF_PATH:l}" != *.pdf ]]; then
      echo "${Y}⚠️ 提示：文件扩展名不是 .pdf，仍将尝试打开。${N}"
    fi
    break
  fi
  echo "${R}❌ 找不到文件：$PDF_PATH（请重新拖入有效文件）${N}"
  echo ""
done

echo ""
echo "${C}[3/4]${N} ${B}排版与每批张数${N}"
while true; do
  printf "每面排几页？1（原版）/ 2（2合一省一半纸）/ 4（4合一极速）${D}[默认 1]${N}："
  if ! read -r NUP; then
    NUP=1
    break
  fi
  NUP="${NUP:-1}"
  if [[ "$NUP" == "1" || "$NUP" == "2" || "$NUP" == "4" ]]; then
    break
  fi
  echo "${R}❌ 仅支持输入 1、2 或 4，请重新输入。${N}"
done

while true; do
  printf "每批最多几张纸？${D}（防喷墨机粘纸重张，建议 8–10）[默认 8]${N}："
  if ! read -r SHEETS; then
    SHEETS=8
    break
  fi
  SHEETS="${SHEETS:-8}"
  if [[ "$SHEETS" =~ ^[1-9][0-9]*$ ]]; then
    break
  fi
  echo "${R}❌ 请输入正整数（如 8），请重新输入。${N}"
done

echo ""
echo "${C}[4/4]${N} ${B}页码范围${N}"
printf "精准页码范围？${D}（如 32-35 用于局部补打；直接回车拆全部页）${N}："
read -r RANGE || RANGE=""

NUP_DESC="原版1合一"
[[ "$NUP" == "2" || "$NUP" == "4" ]] && NUP_DESC="${NUP}合一"
RANGE_DESC="${RANGE:-全部}"

echo ""
echo "${D}────────────────────────────────────────────${N}"
echo "${D}  文件：${PDF_PATH:t}${N}"
echo "${D}  排版：${NUP_DESC}  ·  每批：${SHEETS} 张  ·  范围：${RANGE_DESC}${N}"
echo "${D}────────────────────────────────────────────${N}"

ARGS=("$PDF_PATH" "--nup" "$NUP" "--sheets" "$SHEETS" "--reveal")
if [[ -n "$RANGE" ]]; then
  ARGS+=("--range" "$RANGE")
fi

echo ""
if ! "${RUN[@]}" "${ARGS[@]}"; then
  echo ""
  echo "${R}❌ 处理失败${N}"
  pause_and_exit 1
fi

pause_and_exit 0
