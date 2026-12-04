# 法务文本（治愈睡眠）

两份 Markdown 是唯一源文件，App 内随包渲染，不联网、不跳浏览器：

1. 改本目录的 `privacy-policy.md` / `terms-of-service.md`；
2. 执行 `./scripts/sync-legal.sh`（复制到 `entry/src/main/resources/rawfile/legal/`，文件名 `privacy.md` / `terms.md`）；
3. 重新构建。`LegalDocPage` 用 core-shell 的 `parseLegalMarkdown` 轻量解析（标题 / 列表 / 段落），正文里别用表格。

公开地址（2026-12-01 起自托管，正文即本目录，与 App 内随包渲染的同一份）：

- 隐私政策：<https://auth.zhongbei.tech/legal/cozysleep/privacy>
- 用户协议：<https://auth.zhongbei.tech/legal/cozysleep/terms>

生成与部署见仓库根目录 `scripts/legal-site/README.md`。
