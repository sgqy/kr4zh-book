《韩语DLC》写给懂日语的中文读者，从谚文字母学到 TOPIK 6 级。正文三册，另有一本三册共用的附册。

## v1.1 改了什么

- 六本书都有封面了，在印刷版的压缩包里。
- 给印刷厂看的参考页分成中文和日文两份。
- 书脊按两种厚度的纸各算了一遍。v1.0 的参考页只算了每张 0.10 mm 的纸，用 0.12 mm 的纸印，书脊会比那上面写的宽 2～3 mm。

正文和 v1.0 一样。附册改了“怎么印”一章，“怎么改、怎么编”一章加了编封面的命令。

## 下载哪一份

两个压缩包在本页最下面的 Assets 里：

| 压缩包 | 给谁用 | 里面有什么 |
|---|---|---|
| 屏幕版，RGB<br>`kr4zh-screen-rgb.tar.zst` | 在屏幕上看，或者用家里的打印机印 | 四个 PDF。页面就是成品大小，JIS B5，182 mm × 257 mm |
| 印刷版，CMYK<br>`kr4zh-print-cmyk.tar.zst` | 交给印刷厂 | 六本书的内页和封面。每页四边各带 3 mm 出血，裁好以后是 JIS B5。另有中文、日文的印刷参考页 |

Windows 11 的资源管理器可以直接打开 `.tar.zst`。macOS 和 Linux 先装好 zstd，再运行 `tar -xf 文件名`。

解压以后，内页的文件是哪一本：

| | 屏幕版 | 印刷版 |
|---|---|---|
| 第一册 | `kr4zh-vol1.pdf` | `kr4zh-print-vol1.pdf` |
| 第二册 | `kr4zh-vol2.pdf` | 上本 `kr4zh-print-vol2a.pdf`<br>下本 `kr4zh-print-vol2b.pdf` |
| 第三册 | `kr4zh-vol3.pdf` | 上本 `kr4zh-print-vol3a.pdf`<br>下本 `kr4zh-print-vol3b.pdf` |
| 附册 | `kr4zh-appendix.pdf` | `kr4zh-print-appendix.pdf` |

送印以前，请先看参考页：中文的是 `kr4zh-print-guide-zh.pdf`，日文的是 `kr4zh-print-guide-ja.pdf`，可以直接转给印刷厂。它画出了裁切线和安全线，还列出每本书的书脊和封面尺寸。

封面有两套，只有书脊的宽度不同，按内页纸的厚度选：

| 文件夹 | 内页的纸，每张 | 例如 |
|---|---|---|
| `cover-0.10mm` | 0.10 mm | 80 g/m² 左右的胶版纸，日本的上質紙 70K |
| `cover-0.12mm` | 0.12 mm | 100 g/m² 左右的胶版纸，製本直送的书籍用纸和上質紙 |

每张封面都有 PDF 和 JPG，画面一样，印刷厂收哪种就交哪种。

听力原文、测试答案和索引都在附册里。

## 读之前请知道

- 讲解和题目由 AI（Claude）起草，没有标出处的课文和例句也是。全书没有请韩语母语者审校。拿不准时，请以词典为准。
- 没有录音。听力题可以请人照着附册的原文读，也可以把原文复制到翻译软件里，点朗读。
- 发现不对的地方，请到 [Issues](https://github.com/sgqy/kr4zh-book/issues) 告诉我们。

## 协议

我们写的内容按 [CC BY-NC 4.0](https://creativecommons.org/licenses/by-nc/4.0/deed.zh-hans) 公开，代码按 MIT 公开。收进来的阅读材料保留各自原来的协议，写在那一篇下面。自己印、花钱请打印店代印、印了送人都可以，不能拿去卖。
