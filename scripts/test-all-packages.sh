#!/bin/bash
# 遍历 Packages/ 下所有含源码的包，逐一运行 swift test 并汇总结果。
#
# 用法：
#   scripts/test-all-packages.sh               # 测全部包
#   scripts/test-all-packages.sh A B C         # 只测指定包
#
# 只测指定包时，CI 用 scripts/affected-packages.sh 的结果作为参数，
# 避免每次 push 都把 59 个包各自编译一遍。
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1

# 要测试的包名。为空表示不限制。
REQUESTED=("$@")

PASS=()
FAIL=()
SKIP=()
FLAKY=()

# 少数包需要额外的 swift test 参数。
#
# PluginBook 的每个用例各自建一个 SwiftData ModelContainer；Swift Testing 默认
# 并行跑用例，于是多个容器在同一进程内并发初始化。Core Data 在生成
# derived-attribute trigger 的 SQL 时会对内部共享字典做并发写，随机 SIGSEGV
# （main 分支 CI 上多次命中，位于 _generateTriggerSQL，重试仍崩）。
# 该包串行执行即可避开；串行只慢 0.2s 量级，代价可忽略。
extra_args_for() {
    case "$1" in
        PluginBook) echo "--no-parallel" ;;
        *) echo "" ;;
    esac
}

# 判断某个包是否在 REQUESTED 里。
is_requested() {
    local want
    [ ${#REQUESTED[@]} -eq 0 ] && return 0
    for want in "${REQUESTED[@]}"; do
        [ "${want}" = "$1" ] && return 0
    done
    return 1
}

# 测试进程被信号杀死时，输出里通常没有栈，把系统崩溃报告一起打出来。
# 只收本次测试开始之后生成的报告（stamp 的 mtime 是运行起点），
# 否则会把不相关的历史崩溃一起打出来，淹没真正的栈。
dump_crash_reports() {
    local pkg="$1" stamp="$2"
    local report

    # ReportCrash 是异步落盘的：进程死后往往还要几秒报告才出现，先等一会儿。
    local waited=0
    while [ "$waited" -lt 15 ]; do
        find "${HOME}/Library/Logs/DiagnosticReports" -maxdepth 1 -name '*.ips' -newer "${stamp}" 2>/dev/null | grep -q . && break
        sleep 1
        waited=$((waited + 1))
    done

    for report in $(find "${HOME}/Library/Logs/DiagnosticReports" -maxdepth 1 -name '*.ips' -newer "${stamp}" 2>/dev/null | head -5); do
        if grep -qE "swiftpm-testing-helper|xctest-|PackageTests" "${report}"; then
            echo "::group::💥 ${pkg} 崩溃报告 $(basename "${report}")"
            head -c 200000 "${report}"
            echo
            echo "::endgroup::"
        fi
    done
}

report_failure() {
    local pkg="$1" title="$2" output="$3" exit_code="$4" stamp="$5"
    # 输出完整尾部：只过滤报错行会丢掉崩溃栈，signal 11 这类失败必须看完整输出。
    echo "::group::❌ ${pkg} ${title} (exit ${exit_code})"
    echo "$output" | tail -80
    echo "::endgroup::"
    dump_crash_reports "$pkg" "$stamp"
}

test_count() {
    local line
    line=$(echo "$1" | grep -oE "Test run with [0-9]+ tests? in [0-9]+ suites? passed" | tail -1)
    echo "$line" | grep -oE "[0-9]+" | head -1
}

# 如果没有 Packages 目录或为空，直接跳过
if [ ! -d "Packages" ] || [ -z "$(ls -A Packages 2>/dev/null)" ]; then
    echo "⏭️  没有 Packages 目录或为空，跳过包测试"
    exit 0
fi

for dir in Packages/*/; do
    # 如果 glob 没匹配到任何目录，跳过
    [ -d "$dir" ] || continue
    pkg="$(basename "$dir")"

    # 指定了包名时，其余包直接忽略（不计入「跳过」清单，避免噪音）。
    is_requested "$pkg" || continue

    # 跳过空目录（只剩 .swiftpm 残留）
    if [ ! -d "$dir/Sources" ] || [ -z "$(find "$dir/Sources" -name '*.swift' 2>/dev/null | head -1)" ]; then
        SKIP+=("$pkg")
        continue
    fi

    if [ ! -d "$dir/Tests" ]; then
        SKIP+=("$pkg (无测试)")
        continue
    fi

    # stamp 的 mtime 作为「本次测试开始」的界线，用于筛出本次的崩溃报告。
    stamp="$(mktemp "${TMPDIR:-/tmp}/cisum-test.XXXXXX")"
    extra_args=$(extra_args_for "$pkg")
    # extra_args 有意不加引号：为空时要展开成「没有参数」，而不是一个空字符串参数。
    output=$(cd "$dir" && swift test ${extra_args} 2>&1)
    exit_code=$?

    if [ "${exit_code}" -eq 0 ]; then
        rm -f "$stamp"
        PASS+=("$pkg: $(test_count "$output" | sed 's/^$/unknown/') tests")
        continue
    fi

    report_failure "$pkg" "详细错误" "$output" "${exit_code}" "$stamp"

    # 测试进程被信号杀死（而非断言或编译失败）时重试一次：这类失败是 runner
    # 上偶发的测试宿主崩溃，与用例逻辑无关，重试即可区分偶发与稳定复现。
    if echo "$output" | grep -q "exited with unexpected signal code"; then
        echo "::warning::${pkg} 测试进程被信号杀死，重试一次"
        output=$(cd "$dir" && swift test ${extra_args} 2>&1)
        exit_code=$?
        if [ "${exit_code}" -eq 0 ]; then
            rm -f "$stamp"
            FLAKY+=("$pkg: 首次崩溃，重试通过")
            continue
        fi
        report_failure "$pkg" "重试仍失败" "$output" "${exit_code}" "$stamp"
    fi

    rm -f "$stamp"
    reason=$(echo "$output" | grep -E "error:|signal code|Expectation failed" | head -1)
    FAIL+=("$pkg: ${reason:-测试失败} (exit ${exit_code})")
done

echo "================ 测试结果 ================"
# 指定了包名却一个都没跑起来，说明名字拼错了或包没有测试 —— 这种情况必须报错，
# 否则 CI 会因为「没有失败的包」而静默变绿。
if [ ${#REQUESTED[@]} -gt 0 ] && [ $((${#PASS[@]} + ${#FLAKY[@]} + ${#FAIL[@]})) -eq 0 ]; then
    echo "::error::指定的包一个都没有被测试：${REQUESTED[*]}"
    exit 1
fi
if [ ${#REQUESTED[@]} -gt 0 ]; then
    echo "🎯 本次只测 ${#REQUESTED[@]} 个受影响的包（全量 $(ls -d Packages/*/ 2>/dev/null | wc -l | xargs) 个）"
fi
echo "✅ 通过 (${#PASS[@]})"
if [ ${#PASS[@]} -gt 0 ]; then
    for item in "${PASS[@]}"; do echo "   $item"; done
fi

if [ ${#FLAKY[@]} -gt 0 ]; then
    echo ""
    echo "⚠️  偶发失败、重试通过 (${#FLAKY[@]})"
    for item in "${FLAKY[@]}"; do echo "   $item"; done
fi

if [ ${#FAIL[@]} -gt 0 ]; then
    echo ""
    echo "❌ 失败 (${#FAIL[@]})"
    for item in "${FAIL[@]}"; do echo "   $item"; done
fi

if [ ${#SKIP[@]} -gt 0 ]; then
    echo ""
    echo "⏭️  跳过 (${#SKIP[@]}): ${SKIP[*]}"
fi

[ ${#FAIL[@]} -eq 0 ]