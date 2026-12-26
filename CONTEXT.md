# SeiunEngine 术语表 / Glossary

> 仅记录发布流程使用的术语，不包含实现细节。

## 版本类型

- **正式版（formal release）**：作为版本比较基线的发布。tag 形如 `v<版本>`，版本号可带小写字母后缀；例如 `v0.2.1`、`v0.2.1hotfix`、`v0.2.2`。
- **热修复（hotfix）**：在同一基础版本上修复问题的小版本，本身属于正式版；例如 `v0.2.1hotfix`、`v0.2.2hotfix`。中文公告里写作「v0.2.2 热修复」，英文公告里写作「v0.2.2 hotfix」。
- **联机预发布（Pre-Online）**：`v0.2.2preonline1`–`v0.2.2preonline3` 这类中间发布。有自己的发布页，但不是正式版，也不作为版本比较的基线。
- **Alpha 预发布（Alpha pre-release）**：`v<版本>-alpha.<构建号>` 形式的尝鲜发布。不是正式版，也不作为版本比较的基线。

## 发布物

- **发布公告（Release Notes）**：`release-notes/<版本>.md` 的内容，发布时作为 GitHub Release 正文；英文公告正文中称 Release Notes。
- **完整更新日志（Full Changelog）**：发布页上指向「上一个正式版 → 本次版本」compare 页面的链接，读者可以从这里看到两个版本之间的全部提交。
- **更新日志（Changelog）**：仓库根目录 `CHANGELOG_SeiunEngine.md` 的开发日志，按日期记录主要改动，不等同于某一次发布的发布公告。
