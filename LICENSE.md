# 协议

| 范围 | 协议 |
|---|---|
| **内容**：我们自己写的课文、讲解、例题、文档和数据表（`vol*/`、`front/`、`appendix/`、`data/`、`docs/`、`README.md`），以及编好的 PDF 里的这些部分（`samples/`） | [知识共享 署名 4.0 国际](https://creativecommons.org/licenses/by/4.0/deed.zh-hans)（CC BY 4.0），全文见 [LICENSE-CC-BY-4.0](LICENSE-CC-BY-4.0) |
| **别人的作品**：书里照录、改写的阅读和例句 | 保留各自原来的协议，见下文 |
| **代码**：版式类、脚本、编译环境和测试（`tex/`、`tools/`、`tests/`、`docker/`、`.github/`、`build.sh`） | MIT，全文见 [LICENSE-MIT](LICENSE-MIT) |

我们写的内容可以自由复制、分发、改编，也可以商用，条件只有一个：署名。写明书名、编写者、仓库网址和协议，有改动也要说明，例如：

```text
改编自《韩语DLC》，kr4zh-book 编写者，https://github.com/sgqy/kr4zh-book，CC BY 4.0，有改动。
```

## 别人的作品

阅读材料来自很多地方，协议不一样。各种协议的作品可以收进同一本书，每一篇仍按原来的协议使用，依据见[材料来源](docs/03-材料来源.md#几种协议放在一本书里)。协议写在那一篇下面，书末“材料出处”再列一次。

| 那一篇的协议 | 你能做什么 |
|---|---|
| 公版、CC0、法条和判决 | 随便用 |
| CC BY、韩国公共开放许可（KOGL）第 1 类型、网站声明可以自由利用 | 写明出处就能用，包括商用 |
| CC BY-SA | 写明出处就能用，包括商用。改编以后公开，要沿用同一协议。书里给这一篇加的注释和译文也按同一协议 |
| CC BY-NC、CC BY-NC-SA、KOGL 第 2 类型 | 写明出处，不能用于商业目的 |

协议不许改动的作品，书里只给网址。

### 整本能不能卖

书里只要有一篇不许商用，整本就不能出售。所以有两个版本：

- **普通版**：收全部材料。自己印、送人、免费传播都可以，不能卖。
- **可商用版**：编译时加 `nonc`，例如 `./build.sh vol1 nonc`。不许商用的材料换成网址，整本可以卖，条件是保留署名和各篇的协议说明。

每份 PDF 的版权页写着它能不能出售。现在写好的两课里还没有不许商用的材料，两个版本都可以卖。

### 已经收进来的

| 位置 | 材料 | 协议 |
|---|---|---|
| 第 2 课阅读 | 《訓民正音》例义、制字解，1446 年，文本取自[维基文库](https://zh.wikisource.org/wiki/%E8%A8%93%E6%B0%91%E6%AD%A3%E9%9F%B3) | 公版 |
| 第 12 课阅读 | 改写自韩国国立民俗博物馆《어린이민속사전》“첫눈먹기”条，网站 `www.nfm.go.kr` | KOGL 第 1 类型 |
| 第 12 课例句 | [Tatoeba](https://tatoeba.org/) 的 10 个句子，编号和作者见第一册书末“材料出处” | [CC BY 2.0 FR](https://creativecommons.org/licenses/by/2.0/fr/) |

PDF 里嵌入了 [Noto CJK](https://github.com/notofonts/noto-cjk) 和 [Charis SIL](https://software.sil.org/charis/) 字体的子集，两种字体都按 SIL Open Font License 1.1 授权。

[材料台账](data/sources.tsv)里还登记了没有用进书里的材料，列在那里只是为了查找。
