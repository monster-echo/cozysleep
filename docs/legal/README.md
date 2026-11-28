# 法务文本（治愈睡眠）

两份 Markdown 是唯一源文件，App 内随包渲染，不联网、不跳浏览器：

1. 改本目录的 `privacy-policy.md` / `terms-of-service.md`；
2. 执行 `./scripts/sync-legal.sh`（复制到 `entry/src/main/resources/rawfile/legal/`，文件名 `privacy.md` / `terms.md`）；
3. 重新构建。`LegalDocPage` 用 core-shell 的 `parseLegalMarkdown` 轻量解析（标题 / 列表 / 段落），正文里别用表格。

上架前还需要在 AGC 配置一个可公开访问的隐私政策 URL（挂到 `zhongbei.tech` 下，路径待定），正文以本目录为准。
