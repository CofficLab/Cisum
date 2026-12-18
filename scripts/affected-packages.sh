#!/bin/bash
# 根据 git 变更范围推导「需要测试哪些包」。
#
# 用法：scripts/affected-packages.sh <base-ref> [head-ref]
#
# 输出约定（调用方据此决定跑多少）：
#   空行   → 无法缩小范围，调用方应跑全量
#   NONE   → 本次变更不涉及任何可测包，可以完全跳过
#   其他   → 一行空格分隔的包名，只测这些
#
# 判定规则：
#   - 触及 Packages/ 之外的非文档文件（脚本、workflow、工程配置）→ 全量。
#     这些文件本身没有测试，但它们改变的是「测试怎么跑」，必须整体验证一次。
#   - 包内只有 Tests/、Resources/、*.md 变化 → 只测该包本身。
#     测试和资源不会改变对外契约，依赖它的包不必重测。
#   - 包内 Sources/、Package.swift、Package.resolved 变化 → 该包 +
#     所有（传递）依赖它的包。上游接口或构建配置变了，下游可能编译不过。
#
# 注意：CI runner 上的 /bin/bash 是 3.2（没有关联数组），所以集合用
# 「空格分隔字符串 + awk」表达，不要引入 bash 4 语法。
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1

BASE="${1:?用法: affected-packages.sh <base-ref> [head-ref]}"
HEAD_REF="${2:-HEAD}"

# 基线不可解析（首次推送、force push 后 sha 已不存在）时退回全量。
if ! git rev-parse --verify --quiet "${BASE}^{commit}" >/dev/null; then
    exit 0
fi
if ! git rev-parse --verify --quiet "${HEAD_REF}^{commit}" >/dev/null; then
    exit 0
fi

CHANGED_FILES=$(git diff --name-only "${BASE}" "${HEAD_REF}" 2>/dev/null)
[ -z "${CHANGED_FILES}" ] && exit 0

# —— 第一遍：判断是否需要全量 ——
#
# 文档类变更不影响任何包的编译或行为，直接忽略；其余 Packages/ 之外的文件
# 一律按「影响测试基础设施」处理。
while IFS= read -r file; do
    case "$file" in
        Packages/*) continue ;;
        docs/*|marketing/*) continue ;;
        *.md|*.webp|*.png|*.jpg|*.jpeg|*.gif) continue ;;
        *) exit 0 ;;
    esac
done <<< "${CHANGED_FILES}"

# —— 第二遍：把变更文件归到包，喂给 awk ——
#
# 每条记录一行：
#   TOUCH <包名> <spread|self>   spread = 影响要扩散给依赖者
#   EDGE  <包名> <依赖包名>      包依赖了哪些本地包
#
# 这段逻辑必须放在函数里：bash 3.2 在 $( ... ) 内部解析 case 会失败，
# 而顶层函数体不受影响。
emit_awk_input() {
    while IFS= read -r file; do
        case "$file" in
            Packages/*/*) ;;
            *) continue ;;
        esac

        rest="${file#Packages/}"
        pkg="${rest%%/*}"
        inner="${rest#*/}"

        [ -d "Packages/${pkg}" ] || continue

        case "${inner}" in
            Tests/*|Resources/*|*.md) echo "TOUCH ${pkg} self" ;;
            *) echo "TOUCH ${pkg} spread" ;;
        esac
    done <<< "${CHANGED_FILES}"

    for pkgdir in Packages/*/; do
        pkg="$(basename "${pkgdir}")"
        [ -f "${pkgdir}Package.swift" ] || continue
        # Package.swift 里的本地依赖统一写成 path: "../<包名>"。
        deps=$(grep -oE 'path: *"\.\./[A-Za-z0-9_-]+"' "${pkgdir}Package.swift" 2>/dev/null \
            | sed -E 's#.*\.\./##; s#"$##')
        for dep in ${deps}; do
            echo "EDGE ${pkg} ${dep}"
        done
    done
}

AWK_INPUT=$(emit_awk_input)

# —— 第三遍：反向闭包扩散，迭代到不动点 ——
SELECTED=$(
    printf '%s\n' "${AWK_INPUT}" | awk '
        $1 == "TOUCH" { touched[$2] = 1; if ($3 == "spread") spread[$2] = 1; next }
        $1 == "EDGE"  { edges[$2] = edges[$2] " " $3; next }
        END {
            do {
                changed = 0
                for (pkg in edges) {
                    if (pkg in spread) continue
                    n = split(edges[pkg], deps, " ")
                    for (i = 1; i <= n; i++) {
                        if (deps[i] in spread) {
                            spread[pkg] = 1
                            touched[pkg] = 1
                            changed = 1
                            break
                        }
                    }
                }
            } while (changed)

            for (pkg in touched) print pkg
        }
    '
)

if [ -z "${SELECTED}" ]; then
    echo "NONE"
    exit 0
fi

# —— 输出：只保留真的能跑的包（有 Tests 目录），按名排序保证输出稳定 ——
result=""
for pkg in ${SELECTED}; do
    [ -d "Packages/${pkg}/Tests" ] || continue
    result="${result}${pkg}\n"
done

if [ -z "${result}" ]; then
    echo "NONE"
    exit 0
fi

printf "%b" "${result}" | sort | tr '\n' ' ' | sed -E 's/ +$//'
echo