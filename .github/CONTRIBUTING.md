# Contributing & Issue Guidelines / 贡献与 Issue 规则

SeiunEngine is a hobby project maintained by one person in their spare time. Bug reports, feature suggestions and documentation fixes are welcome — please keep them useful and on topic.
SeiunEngine 是由个人在业余时间维护的项目，欢迎反馈 Bug、功能建议和文档补充，但请保持内容有用、切题。

## What belongs here / 适用范围

- Bugs in the engine itself — desktop, Android, iOS, HTML5, and so on. / 引擎本身的 Bug（桌面、Android、iOS、HTML5 等）。
- Feature suggestions for the base engine. / 对基础引擎的功能建议。
- Missing or unclear documentation. / 文档缺失或说不清楚的地方。
  Issues in the bundled online server (`server/`) are welcome too: include the server version, logs and the affected endpoint. 仓库自带的联机服务端问题也可以提，请附版本、日志和相关接口。
- **Not here:** bugs caused by your own mod or Lua script (check your code or ask the mod author first). / 自己的模组或 Lua 脚本导致的问题不在此受理，请先检查自己的代码或联系模组作者。
- **Not here:** third-party data lists. `server/EMAIL_BLACKLIST` is a snapshot of [disposable-email-domains](https://github.com/mohong2/FNF-SeiunEngine/blob/main/server/EMAIL_BLACKLIST) plus local entries; if a domain is wrongly listed, report it to that project first, then sync the snapshot here. See "Email blocklist" in [server/README.md](https://github.com/mohong2/FNF-SeiunEngine/blob/main/server/README.md). / 第三方名单不在受理范围。`server/EMAIL_BLACKLIST` 是 disposable-email-domains 的快照加本地条目；域名误报请先找上游，再同步过来。
- **Not here:** bulk / automated filing across repositories, or promotion for third-party services. / 不接受跨仓库批量刷 issue，也不接受借 issue 宣传第三方服务。

## Before you file / 提交前

1. Search existing issues and the docs first. / 先搜索已有 issue 和文档。
2. Use the latest release or commit, and test without source edits, mods or changed settings where possible. / 用最新发布版或 commit，尽量去掉源码改动、模组和设置改动后复测。
3. Fill in every required field. Paste logs as text, not just screenshots; for Android native crashes see [docs/android-crash-reports.md](https://github.com/mohong2/FNF-SeiunEngine/blob/main/docs/android-crash-reports.md). / 填全必填项；日志请贴完整文字，不要只发截图；安卓原生崩溃见 docs/android-crash-reports.md。
4. Include version / commit, platform, exact reproduction steps, actual vs expected result, and what you changed. / 附版本或 commit、平台、具体复现步骤、实际与预期结果、以及你改过什么。
5. English and 中文 are both fine. / 中英文都可以。

## AI-generated reports / AI 生成的报告

AI tools may help you write, but a human must actually reproduce the problem and verify the facts before submitting. Unverified reports, mass-posted templates, or issues without real information will be closed.
可以用 AI 辅助整理，但必须有人实际复现并核实内容。未经核实的 AI 报告、批量群发的模板或没有任何实际信息的 issue 会被直接关闭。

## Feature requests / 功能建议

Read the list inside the Feature Request form first. 6K+/etc. key-mode support, winning icons and the Stage Editor are not up for discussion. / 先读 Feature Request 模板里的不接受清单：6K+ 等按键模式支持、胜利图标、关卡编辑器不再讨论。
Code or performance optimizations: open a pull request instead of an issue. / 代码、性能优化请直接提 PR，而不是开 issue。
Explain what problem it solves and why a Lua mod / hscript cannot do it today. / 说明要解决什么问题，以及为什么现在用 Lua 模组 / hscript 做不到。

## What gets closed / 会被关闭的情况

- Missing required information after one reminder. / 提醒一次后仍缺少基本信息。
- Duplicate questions, or issues that are already answered in the docs. / 重复提问，或文档里已有答案。
- Out of scope: bugs in your own mod, third-party lists, promotion. / 不在受理范围：自己模组的 Bug、第三方名单、推广。
- AI-generated / unverified, mass-posted, or promotional issues. / AI 生成且未核实、批量群发或带推广性质的 issue。
- Feature requests that are on the rejected list. / 不接受清单里的功能请求。

## Pull requests / PR

- Keep changes focused; describe what changed, why, and how you tested it. / 保持改动聚焦，说明改了什么、为什么、怎么测试的。
- For server changes, run the type check / build before opening the PR. / 服务端改动请先跑过类型检查 / 构建。
- Do not bundle unrelated formatting changes. / 不要夹带无关的格式化改动。

## Maintainer note / 维护说明

One maintainer, no fixed timeline. A closed issue is not ignored — a PR is always welcome. / 单人维护，没有固定时间表。关闭不代表无视，随时欢迎 PR。
