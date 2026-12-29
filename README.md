# 韩语DLC

写给懂日语的中文读者的韩语教材。中文和日语是你已经装好的本体，韩语是扩展包。

全套三册，从谚文字母学到 TOPIK 6 级。另有一本附册，放听力原文、测试答案、三册合用的索引、材料出处和编写说明。开本 B5，按书籍的双面格式排，可以自己印。

> [!IMPORTANT]
> 三册都写完了。课文、讲解和例题由 AI（Claude）起草，没有请韩语母语者审校，读的时候请留意。发现不对的地方，请到 [Issues](https://github.com/sgqy/kr4zh-book/issues) 告诉我们。

## 下载

| | 里面有什么 | 页数 | 屏幕版 | 印刷版 |
|---|---|---:|---|---|
| 第一册 | 前言、凡例、30 课、四次阶段测试 | 308 | [PDF](https://github.com/sgqy/kr4zh-book/releases/latest/download/kr4zh-vol1.pdf) | [PDF](https://github.com/sgqy/kr4zh-book/releases/latest/download/kr4zh-print-vol1.pdf) |
| 第二册 | 14 个单元、阶段测试、模拟考试 | 560 | [PDF](https://github.com/sgqy/kr4zh-book/releases/latest/download/kr4zh-vol2.pdf) | [上](https://github.com/sgqy/kr4zh-book/releases/latest/download/kr4zh-print-vol2a.pdf)、[下](https://github.com/sgqy/kr4zh-book/releases/latest/download/kr4zh-print-vol2b.pdf) |
| 第三册 | 14 个单元、阶段测试、模拟考试 | 583 | [PDF](https://github.com/sgqy/kr4zh-book/releases/latest/download/kr4zh-vol3.pdf) | [上](https://github.com/sgqy/kr4zh-book/releases/latest/download/kr4zh-print-vol3a.pdf)、[下](https://github.com/sgqy/kr4zh-book/releases/latest/download/kr4zh-print-vol3b.pdf) |
| 附册 | 听力原文、测试答案、网上延伸；语法、词汇、汉字三种索引；材料出处；怎么校对、怎么印 | 207 | [PDF](https://github.com/sgqy/kr4zh-book/releases/latest/download/kr4zh-appendix.pdf) | [PDF](https://github.com/sgqy/kr4zh-book/releases/latest/download/kr4zh-print-appendix.pdf) |

在屏幕上看，或者用家里的打印机印，请用屏幕版。印刷版交给印刷厂：CMYK 颜色，四边各带 3 mm 出血，第二、三册太厚，各分成上、下两本。裁切线画在[印刷参考页](https://github.com/sgqy/kr4zh-book/releases/latest/download/kr4zh-print-guide.pdf)里，每本书的封面和书脊尺寸也在那里。

三册一共选了 603 篇阅读，其中 141 篇自编，其余都是公开的文本。

![第一册第 102、103 页：第 12 课的短文、接法表和语法](docs/preview.png)

## 和别的教材有什么不同

- **汉字写在谚文上方。** 正文始终是纯谚文，上方的小字汉字帮你认词，越往后注得越少，第三册不注。第一、二册每课末尾把课文去掉汉字再排一遍。
- **语法只对照日语。** 日语能直接平移的只列对照表，篇幅留给日语会误导你的地方。
- **发音给三种参照。** 每个音有 IPA，再给普通话、英语、日语里最接近的音。普通话连声调一起给。
- **汉字有推音规律。** 普通话 -ng 对 ㅇ，日语音读的く、つ、ふ 对 ㄱ、ㄹ、ㅂ。规律都统计过，写明百分比。
- **阅读题材杂。** 除了民间故事和近代小说，还有电竞、K-pop、都市传说、炸鸡配啤酒、宪法裁判所的决定和技术文档。每册都有 18 类以上。
- **颜色有固定的意思。** 靛蓝是汉字，青绿是语法，朱红是读音。色盲读者也能分清正文和语法标记。

## 自己编译

需要 Docker。先构建一次镜像，再编想要的那一册或那一课：

```bash
docker build -t kr4zh-book docker
./build.sh vol1
./build.sh vol1/l12.tex
```

PDF 分别在 `build/vol1/vol1.pdf` 和 `build/vol1-l12/vol1-l12.pdf`。在命令后面加 `print`，得到印刷版。

镜像 216 MB，只支持 x86-64。第一次编译要建字体缓存，多花 1～3 min，以后一课约 19 s，整册不到 1 min。编译时占 4～6 GB 内存。

手边有别的 TeX Live 2026 镜像也可以用，要装的宏包和字体见[编译环境](docs/02-版式与工具链.md#编译环境)。

## 想多了解一点

| 文档 | 内容 |
|---|---|
| [编写思路](docs/00-编写思路.md) | 写给谁、分几册、一课怎么学、汉字和语法怎么讲 |
| [课程大纲](docs/01-课程大纲.md) | 58 个教学单位怎么排，语法和阅读按什么顺序来 |
| [版式与工具链](docs/02-版式与工具链.md) | 颜色、命令、版面检查、内容检查、编译环境。想改书或者借用版式的人看 |
| [材料来源](docs/03-材料来源.md) | 阅读材料从哪里来，哪些协议的能收 |
| [校对记录](docs/04-校对记录.md) | 每次校对改了什么、为什么改 |

## 报勘误

在 [Issues](https://github.com/sgqy/kr4zh-book/issues) 里选“报告勘误”，写明课号、原句和你的依据。如果你的母语是韩语，只说“这句不自然”也很有帮助。

## 协议

- **我们写的内容**按 [CC BY-NC 4.0](https://creativecommons.org/licenses/by-nc/4.0/deed.zh-hans) 公开。你可以复制、改编、印刷和送人，条件是署名，并且不用于商业目的。
- **收进来的阅读材料**保留各自原来的协议，写在那一篇下面。
- **代码**按 [MIT](LICENSE-MIT) 公开，包括版式类和脚本。

整本书不能拿去卖。自己印、花钱请打印店代印、印了送人都可以。怎么署名、收了哪些别人的作品，见 [LICENSE.md](LICENSE.md)。
