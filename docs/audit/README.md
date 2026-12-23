# 审计分报告索引

总览与优先级：[../代码审计报告.md](../代码审计报告.md)（2026-12-23，基线 00f70b7）

| 文件 | 范围 | 发现数（按报告标注） |
|---|---|---|
| app-account.md | App 壳层 + User + Setting（80 文件 / 10,788 行） | 1 P0 + 13 P1 + 13 P2 |
| academic.md | Education/Academic（29 文件 / 4,302 行） | 3 P0 + 2 P1 + 10 P2 |
| choose-course.md | Education/ChooseCourse（25 文件 / 7,301 行） | 11 P1 + 11 P2 |
| education-other.md | Course + ITC + TeachingEvaluation（20 文件 / 3,992 行） | 1 P0 + 12 P1 + 27 P2 |
| curriculum-schedule.md | Curriculum + Schedule（58 文件 / 10,150 行） | 6 P1 + 4 P2 |
| life.md | Life（56 文件 / 6,201 行） | 5 P0 + 10 P1 + 19 P2 |
| health-ai-widgets.md | Health + AI + Widget（36 文件 / 6,499 行） | 1 P0 + 11 P1 + 21 P2 |
| core-quality.md | Core + PaletteKit + 测试/工程 | 11 P1 + 4 P2 |

各分报告编号互相独立（AC-x、LF-x、CQ-x、CS-x）；引用时请带域前缀。审计为静态审计 + 少量离线/HTTP 验证，未跑全量构建与真机。
