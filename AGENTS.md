# ScrollSee 项目约定

## 发布 TestFlight

用户明确说“发布一个新测试版本”或表达同等发布意图时，直接执行以下流程。日常提交、推送 main、合并 PR 和询问发布进度均不打标签。

1. 检查工作区和待发布差异，确认没有签名材料、私钥、个人配置或设计交付包。保留无关的本地改动。将本次已授权发布的代码提交并推送到 main。已有目标提交时无需空提交。
2. 执行 `git fetch origin main --tags`，确认目标提交在远端 main 上。默认发布最新的 `origin/main`。若同一请求已有标签在运行，继续跟踪原任务。
3. 标签格式为 `testflight-YYYYMMDD-N`。按北京时间取日期，检查本地和远端同日标签，取最大数字序号加一，首个用 1。创建附注标签并单独推送，例如设置好 tag 和 sha 后执行以下命令。

   ```sh
   git tag -a "$tag" "$sha" -m "ScrollSee TestFlight $tag"
   git push origin "refs/tags/$tag"
   ```

4. 由标签工作流自动复用同一提交在 main 上成功的完整验证。进行中则等待，缺少记录则补测，失败时阻止发布。无需手动重复触发测试。跟踪该标签对应的 GitHub Actions 运行，核对测试、归档和 Apple 接收结果，报告标签、构建号和运行链接。失败时先排查，上传状态不明时先确认 Apple 是否已接收。禁止覆盖、移动或批量推送标签。

仅在 GitHub 托管运行器上构建和上传发布版本。凭据只使用本仓库的 testflight 环境，不改动其他项目。禁止提交或打印 Signing/、本地签名配置和密钥内容。详见 [TestFlight 说明](Docs/TestFlight.md)。
