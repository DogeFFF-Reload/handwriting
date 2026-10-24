"""识别实测（第 0–4 小时）：同一份墨迹，MyScript 在 iPad 示例 App 里认，Flash 由本脚本对截图调用，对比准确率和耗时。

用法：
    # 1. 截图放到 shots/，文件名 S01.png，黄金行连写三遍时用 S01-1.png、S01-2.png、S01-3.png
    # 2. MyScript 的结果手工记进 myscript.csv（列：id,rep,latex,ms），rep 从 1 开始
    # 3. 调 Flash 并出报告：
    set DASHSCOPE_API_KEY=sk-...
    python bench.py --shots shots --myscript myscript.csv
    # 只重新打分（不调模型）：
    python bench.py --score-only results.csv --myscript myscript.csv

只依赖 Python 标准库。脚本不进工程。
"""

import argparse
import base64
import csv
import json
import os
import re
import statistics
import sys
import time
import urllib.request
from dataclasses import dataclass, field
from pathlib import Path

from normalize import clean_latex, equivalent

HERE = Path(__file__).resolve().parent
DEFAULT_BASE_URL = "https://dashscope-intl.aliyuncs.com/compatible-mode/v1"

# 判定标准（报告「识别实测 · 判定标准」）
GOLDEN_REPS = 3
OVERALL_MIN_CORRECT = 16
MYSCRIPT_MAX_MS = 500
FLASH_P90_MAX_MS = 2000


@dataclass
class Sample:
    id: str
    mode: str
    latex: str
    focus: str
    golden: bool


@dataclass
class Attempt:
    id: str
    rep: int
    latex: str
    ms: float
    error: str = ""


@dataclass
class EngineReport:
    name: str
    attempts: dict = field(default_factory=dict)  # id -> [Attempt]

    def add(self, attempt: Attempt):
        self.attempts.setdefault(attempt.id, []).append(attempt)


def load_samples() -> list[Sample]:
    with open(HERE / "samples.csv", encoding="utf-8") as f:
        return [Sample(r["id"], r["mode"], r["latex"], r["focus"], r["golden"] == "1") for r in csv.DictReader(f)]


def load_prompts() -> dict:
    return json.loads((HERE / "prompts.json").read_text(encoding="utf-8"))


def shot_files(shots: Path, sample_id: str) -> list[tuple[int, Path]]:
    found = []
    for p in sorted(shots.glob(f"{sample_id}*.png")):
        m = re.fullmatch(rf"{sample_id}(?:-(\d+))?\.png", p.name)
        if m:
            found.append((int(m.group(1) or 1), p))
    return found


def call_flash(image: Path, prompt: str, model: str, base_url: str, api_key: str, timeout: float) -> tuple[str, float]:
    data_url = "data:image/png;base64," + base64.b64encode(image.read_bytes()).decode()
    body = {
        "model": model,
        "messages": [{"role": "user", "content": [
            {"type": "image_url", "image_url": {"url": data_url}},
            {"type": "text", "text": prompt},
        ]}],
        "stream": False,
        "temperature": 0,
        "max_tokens": 300,
        "enable_thinking": False,
    }
    req = urllib.request.Request(
        base_url.rstrip("/") + "/chat/completions",
        data=json.dumps(body).encode(),
        headers={"Authorization": f"Bearer {api_key}", "Content-Type": "application/json"},
        method="POST",
    )
    started = time.perf_counter()
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        payload = json.loads(resp.read())
    ms = (time.perf_counter() - started) * 1000
    return clean_latex(payload["choices"][0]["message"]["content"]), ms


def run_flash(samples, shots: Path, args) -> EngineReport:
    api_key = os.environ.get("DASHSCOPE_API_KEY")
    if not api_key:
        sys.exit("缺少环境变量 DASHSCOPE_API_KEY")
    prompts = load_prompts()
    report = EngineReport("Flash")
    for s in samples:
        files = shot_files(shots, s.id)
        if not files:
            print(f"  {s.id}: 没有截图，跳过")
            continue
        prompt = prompts["recognition"] + prompts["mode_hints"][s.mode]
        for rep, path in files:
            try:
                latex, ms = call_flash(path, prompt, args.model, args.base_url, api_key, args.timeout)
                attempt = Attempt(s.id, rep, latex, ms)
            except Exception as e:  # noqa: BLE001 — 实测脚本，记下错误继续跑
                attempt = Attempt(s.id, rep, "", args.timeout * 1000, error=str(e))
            report.add(attempt)
            mark = "✓" if equivalent(attempt.latex, s.latex) else "✗"
            print(f"  {s.id}-{rep} {mark} {attempt.ms:6.0f} ms  {attempt.latex or attempt.error}")
    return report


def load_attempts(path: Path, name: str) -> EngineReport:
    report = EngineReport(name)
    with open(path, encoding="utf-8") as f:
        for r in csv.DictReader(f):
            report.add(Attempt(r["id"], int(r.get("rep") or 1), r.get("latex", ""), float(r.get("ms") or 0),
                               r.get("error", "")))
    return report


def save_attempts(report: EngineReport, path: Path):
    with open(path, "w", encoding="utf-8", newline="") as f:
        w = csv.writer(f)
        w.writerow(["id", "rep", "latex", "ms", "error"])
        for attempts in report.attempts.values():
            for a in attempts:
                w.writerow([a.id, a.rep, a.latex, f"{a.ms:.0f}", a.error])


def percentile(values: list[float], q: float) -> float:
    if not values:
        return float("nan")
    if len(values) == 1:
        return values[0]
    return statistics.quantiles(values, n=100, method="inclusive")[int(q) - 1]


@dataclass
class Score:
    correct_samples: int
    tested_samples: int
    golden_ok: bool
    golden_detail: dict
    p50: float
    p90: float
    passes: bool


def score(report: EngineReport, samples: list[Sample], max_ms: float, use_p90: bool) -> Score:
    by_id = {s.id: s for s in samples}
    correct = 0
    tested = 0
    golden_detail = {}
    for s in samples:
        attempts = report.attempts.get(s.id, [])
        if not attempts:
            if s.golden:
                golden_detail[s.id] = "没测"
            continue
        tested += 1
        all_right = all(equivalent(a.latex, by_id[s.id].latex) for a in attempts)
        correct += all_right
        if s.golden:
            right = sum(equivalent(a.latex, s.latex) for a in attempts)
            golden_detail[s.id] = f"{right}/{len(attempts)}"
    golden_ok = all(
        len(report.attempts.get(s.id, [])) >= GOLDEN_REPS
        and all(equivalent(a.latex, s.latex) for a in report.attempts[s.id])
        for s in samples if s.golden
    )
    times = [a.ms for attempts in report.attempts.values() for a in attempts if not a.error]
    p50, p90 = percentile(times, 50), percentile(times, 90)
    fast = (p90 if use_p90 else max(times, default=float("inf"))) < max_ms
    passes = golden_ok and correct >= OVERALL_MIN_CORRECT and fast
    return Score(correct, tested, golden_ok, golden_detail, p50, p90, passes)


def choose(myscript: Score | None, flash: Score | None) -> str:
    """选择规则：MyScript 达标就优先用它（设备上运行，不依赖网络）；只有 Flash 达标就用 Flash；
    两边都不达标，演示走录好的 LaTeX 回放，同时把黄金行的写法练熟。"""
    if myscript and myscript.passes:
        return "MyScript"
    if flash and flash.passes:
        return "Flash"
    return "回放"


def print_score(name: str, s: Score):
    print(f"\n{name}")
    print(f"  整体：{s.correct_samples}/{s.tested_samples} 条全对（要求 ≥ {OVERALL_MIN_CORRECT}/20）")
    print(f"  黄金行（每条 {GOLDEN_REPS} 遍全对）：{'达标' if s.golden_ok else '不达标'}  {s.golden_detail}")
    print(f"  耗时：p50 {s.p50:.0f} ms，p90 {s.p90:.0f} ms")
    print(f"  结论：{'达标' if s.passes else '不达标'}")


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--shots", type=Path, help="截图目录")
    ap.add_argument("--myscript", type=Path, help="MyScript 手工记录的 CSV（id,rep,latex,ms）")
    ap.add_argument("--score-only", type=Path, help="不调模型，直接给已有的 Flash 结果 CSV 打分")
    ap.add_argument("--out", type=Path, default=HERE / "results.csv", help="Flash 结果写到这里")
    ap.add_argument("--model", default=os.environ.get("FLASH_MODEL", "qwen3.8-flash"), help="以百炼控制台为准")
    ap.add_argument("--base-url", default=os.environ.get("DASHSCOPE_BASE_URL", DEFAULT_BASE_URL))
    ap.add_argument("--timeout", type=float, default=15)
    args = ap.parse_args(argv)

    samples = load_samples()
    flash = None
    if args.score_only:
        flash = load_attempts(args.score_only, "Flash")
    elif args.shots:
        print(f"调用 {args.model} …")
        flash = run_flash(samples, args.shots, args)
        save_attempts(flash, args.out)
        print(f"结果已写入 {args.out}")

    myscript = load_attempts(args.myscript, "MyScript") if args.myscript else None
    if not flash and not myscript:
        ap.error("至少给 --shots、--score-only 或 --myscript 之一")

    my_score = score(myscript, samples, MYSCRIPT_MAX_MS, use_p90=True) if myscript else None
    flash_score = score(flash, samples, FLASH_P90_MAX_MS, use_p90=True) if flash else None
    if my_score:
        print_score("MyScript（设备上，耗时要求 < 500 ms）", my_score)
    if flash_score:
        print_score("Flash（含网络，p90 要求 < 2 s）", flash_score)
    print(f"\n选择：{choose(my_score, flash_score)}")


if __name__ == "__main__":
    main()
