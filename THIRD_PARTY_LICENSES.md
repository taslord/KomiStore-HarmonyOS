# 第三方开源组件与许可

Komi 下载（Komi Store 鸿蒙版）基于 Komi Store 移植，并使用了以下开源组件，在此向所有开源作者致谢。

| 组件 | 版本 | 用途 | 许可 | 版权/项目 |
| --- | --- | --- | --- | --- |
| Komi Store（原项目） | — | 鸿蒙版移植基础 | Apache License 2.0 | 原项目作者，见仓库 `LICENSE`、`NOTICE` |
| markdown-it | 14.1.0 | README 本地 Markdown 渲染 | MIT | Copyright (c) 2014-2024 Vitaly Puzrin, Alex Kocharin；<https://github.com/markdown-it/markdown-it> |
| DOMPurify | 3.2.4 | README 原始 HTML 净化，防止脚本注入 | Apache License 2.0 或 MPL 2.0（双许可） | Copyright Cure53 and other contributors；<https://github.com/cure53/DOMPurify> |
| github-markdown-css | 5.8.1 | GitHub 暗色 README 样式 | MIT | Copyright (c) Sindre Sorhus；<https://github.com/sindresorhus/github-markdown-css> |
| ECDICT | — | 内置离线英汉词库（整理精简） | MIT | Copyright (c) skywind3000；<https://github.com/skywind3000/ECDICT> |

## MIT License

Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

## Apache License 2.0 与 MPL 2.0

- Apache License 2.0 全文见项目根目录 `LICENSE`。
- Mozilla Public License 2.0 全文见 <https://www.mozilla.org/MPL/2.0/>。
- 本项目未修改 markdown-it、DOMPurify、github-markdown-css 的源代码，相关文件原样内嵌于 `entry/src/main/resources/rawfile/`；ECDICT 数据经过精简整理后内嵌为 `dict_en_zh.txt`。

应用内路径：设置 → 隐私与合规 → 查看开源许可（离线 `licenses.html`）。