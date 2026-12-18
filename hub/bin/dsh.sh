#!/usr/bin/env bash
# ═════════════════════════════════════════════════════════════════════
# bin/dsh.sh —— 在本机找到 DeepSeek Harness 的 CLI 并启动
#
# 为什么需要这个包装脚本:
#   DSH 是「本机安装」的软件,安装位置因机器而异。如果清单里直接写死
#   /e/Software/... 这种绝对路径,把这个项目拷到 U 盘插到别的电脑就废了 ——
#   而那正是这个项目的初衷(移动便携)。
#   所以路径不写在清单里,而是由本脚本在运行时按优先级现找。
#
# 用法:
#   bash bin/dsh.sh           启动 DSH 网页端(默认 --profile web)
#   bash bin/dsh.sh --probe   只探测,找到就 exit 0(供 check-agents.sh 调用)
#   bash bin/dsh.sh --print   打印找到的路径
#
# 查找顺序:
#   1. 环境变量 $DSH_BIN(最高优先级,临时覆盖用)
#   2. 本脚本同级的 bin/dsh.path 文件里写的一行路径
#   3. PATH 上的 dsh 命令
#   4. 常见安装位置
#   5. 项目根目录下的便携版 ./dsh/
# ═════════════════════════════════════════════════════════════════════
set -uo pipefail

SELF_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
HUB_DIR="$(cd -- "$SELF_DIR/.." && pwd)"
REL='resources/app/node_modules/@deepseek-ai/dsh/lib/bin.js'

_found=''

# 0) 包内便携版 **桌面版** 优先。
#    盘上 DSH\ 是一整套桌面版(App\ + data\),它的数据目录里有且只有 desktop
#    profile —— 用 CLI 的 --profile web 起不来(EADDRINUSE 只是表象,根本原因是
#    盘内没有 web profile)。正确入口是它自带的引导器:启动便携版.bat → .ps1,
#    它会把 DSH_HOME 指到盘内 data\(技能、会话、设置全在盘里,不碰宿主 ~\.dsh),
#    拉起来之后 3 秒存活校验就返回,不会阻塞菜单。
_PORTABLE_BAT=""
for cand in "$HUB_DIR/../DSH/启动便携版.bat" "$HUB_DIR/dsh/启动便携版.bat"; do
    [[ -f "$cand" ]] && { _PORTABLE_BAT="$cand"; break; }
done
# 1) 环境变量
if [[ -n "${DSH_BIN:-}" && -f "${DSH_BIN:-}" ]]; then
    _found="$DSH_BIN"
fi

# 2) bin/dsh.path(用户手工写一行,最省事)
if [[ -z "$_found" && -f "$SELF_DIR/dsh.path" ]]; then
    _line="$(head -1 "$SELF_DIR/dsh.path" 2>/dev/null | tr -d '\r')"
    [[ -n "$_line" && -f "$_line" ]] && _found="$_line"
fi

# 3) PATH 上的 dsh
if [[ -z "$_found" ]]; then
    _p="$(command -v dsh 2>/dev/null || true)"
    [[ -n "$_p" ]] && _found="$_p"
fi

# 4) 常见安装位置。
#    不用 find 全盘扫(太慢),而是枚举已知的安装根目录。
#    Windows 上 DSH 的典型落点:
#      %LOCALAPPDATA%\Programs\deepseek-harness\
#      C:\Program Files\deepseek-harness\
#      以及各盘的 \Software\deepseek-harness\(用户习惯)
if [[ -z "$_found" ]]; then
    _roots=()
    [[ -n "${LOCALAPPDATA:-}" ]] && _roots+=("$LOCALAPPDATA/Programs")
    _roots+=("/c/Program Files" "/c/Program Files (x86)")
    for d in c d e f g; do _roots+=("/$d/Software"); done

    for r in "${_roots[@]}"; do
        [[ -d "$r" ]] || continue
        for name in "DSH NEXT" "deepseek-harness" "DSH"; do
            for cand in "$r/$name/$REL" "$r/deepseek-harness/$name/$REL"; do
                [[ -f "$cand" ]] && { _found="$cand"; break 3; }
            done
        done
    done
fi

# 5) 项目内的便携版
if [[ -z "$_found" ]]; then
    for cand in "$HUB_DIR/dsh/App/$REL" "$HUB_DIR/dsh/$REL" "$HUB_DIR/../DSH/App/$REL"; do
        [[ -f "$cand" ]] && { _found="$cand"; break; }
    done
fi

# ── 输出 ────────────────────────────────────────────────────────────
case "${1:-}" in
    --probe|--print)
        # 有包内便携版桌面版也算"就绪" —— 这也是最该走的那条路
        if [[ -n "$_PORTABLE_BAT" ]]; then
            printf '%s\n' "$_PORTABLE_BAT"
            exit 0
        fi
        if [[ -n "$_found" ]]; then
            printf '%s\n' "$_found"
            exit 0
        fi
        [[ "${1:-}" == '--probe' ]] && exit 1
        printf 'dsh.sh: 找不到 DeepSeek Harness\n' >&2
        printf '  把下面这一行路径写进 %s 即可:\n' "$SELF_DIR/dsh.path" >&2
        printf '    <你的 DSH 安装目录>/%s\n' "$REL" >&2
        printf '  或者用环境变量:export DSH_BIN=<路径>\n' >&2
        exit 1
        ;;
esac

if [[ -z "$_found" ]]; then
    printf '找不到 DeepSeek Harness(DeepSeek Harness 的 CLI 入口)。\n' >&2
    printf '\n' >&2
    printf '请二选一:\n' >&2
    printf '  1) 把路径写进 %s,内容是一行:\n' "$SELF_DIR/dsh.path" >&2
    printf '     <安装目录>/%s\n' "$REL" >&2
    printf '  2) 设置环境变量 DSH_BIN 指向同一个文件\n' >&2
    printf '\n按 Enter 返回菜单...' >&2
    read -r _ || true
    exit 1
fi

# 默认参数:没有实参时补 --profile web(网页端)。
# ⚠ 这里踩过一个隐蔽的坑:原来写的是
#      exec node "$_found" "${@:---profile web}"
#   —— 加引号后 bash 把 "--profile web" 当成**一个参数**传下去,
#   于是 DSH CLI 收到的 profile 名是整串,判定为"没给 profile",
#   直接报 `error: --profile <name> is required` 并 exit 1
#   (TUI 里看到的就是「点了 DSH 立刻退出」)。
#   正确做法是用 set -- 补成两个独立参数。
#   --port 0 让系统自己挑空闲端口:这台机器上可能已经有一个 DSH 在跑并占着
#   3080,固定端口会直接 EADDRINUSE 启动失败(实测报错原文:
#   `Failed plugins (1): webserver (required) ... listen EADDRINUSE 127.0.0.1:3080`)。
#   用 0 之后永远起得来,CLI 会把实际地址打印出来并顺手打开浏览器。
# 包内便携版桌面版:交给它自己的引导器(中文文件名在 Git Bash 下用 cmd //c 调,
# 实测可行:启动器会打印「数据目录: <盘>\DSH\data」并做 3 秒存活校验)。
if [[ -n "$_PORTABLE_BAT" ]]; then
    _pdir="$(dirname -- "$_PORTABLE_BAT")"
    # ⚠ 关键:必须清掉 ELECTRON_RUN_AS_NODE。
    #   DSH 桌面版自己就是 Electron 应用,它派生出来的 shell(以及从它的终端里
    #   再启动的任何东西)都会继承 ELECTRON_RUN_AS_NODE=1。带着这个变量去启动
    #   另一个 Electron 主程序,主程序会退化成 Node 运行时 ——
    #   不建窗口、不写日志、静默 exit 0,表现就是「点 DSH 没反应/闪一下」。
    #   实测:同一个 exe,带变量 = 0 个窗口进程;清掉 = 5 个进程 + 窗口正常加载。
    #   env -u 是最干净的做法,不依赖调用方是谁。
    ( cd -- "$_pdir" && env -u ELECTRON_RUN_AS_NODE cmd //c "启动便携版.bat" )
    exit $?
fi

if (( $# == 0 )); then
    set -- --profile web --port 0
fi
exec node "$_found" "$@"
