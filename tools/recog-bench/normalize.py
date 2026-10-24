"""识别实测的归一化与清洗，规则与 ios/Sources/TutorCore/Recognition/LatexNormalizer.swift、
server/Sources/ServerCore/DashScope.swift 的 cleanLatex 保持一致。"""

import re

_SPACES = ["\\,", "\\;", "\\:", "\\!", "\\ ", "\\quad", "\\qquad"]
_TIMES = ["\\cdot", "\\times", "*", "×", "·"]
_MINUS = ["−", "－", "–"]


def normalize(latex: str) -> str:
    """报告第 4 条：去掉空格；\\cdot、\\times 和省略乘号视为相同；^{2} 和 ^2 视为相同；全角的 − 和 - 视为相同。
    另外把 \\, 这类 LaTeX 间距命令也当空格去掉。"""
    s = latex
    for sp in _SPACES:
        s = s.replace(sp, "")
    s = "".join(ch for ch in s if not ch.isspace())
    for t in _TIMES:
        s = s.replace(t, "")
    for m in _MINUS:
        s = s.replace(m, "-")
    # 只拆单个字符的花括号：^{2} -> ^2，^{12} 保持原样
    return re.sub(r"\^\{(.)\}", r"^\1", s)


def equivalent(a: str, b: str) -> bool:
    return normalize(a) == normalize(b)


def clean_latex(raw: str) -> str:
    """模型偶尔会包上 ```latex、$…$、\\[…\\] 或加一句说明，统一剥掉，只留第一行公式。"""
    s = raw.strip()
    if s.startswith("```"):
        s = "\n".join(line for line in s.split("\n") if not line.startswith("```"))
    lines = [line.strip() for line in s.split("\n")]
    s = next((line for line in lines if line), "")
    for prefix in ("LaTeX:", "LaTeX：", "latex:"):
        if s.startswith(prefix):
            s = s[len(prefix):].strip()
    for open_, close in (("$$", "$$"), ("$", "$"), ("\\[", "\\]"), ("\\(", "\\)")):
        if s.startswith(open_) and s.endswith(close) and len(s) >= len(open_) + len(close):
            s = s[len(open_):len(s) - len(close)].strip()
            break
    while s and s[-1] in "。.，,":
        s = s[:-1]
    return s
