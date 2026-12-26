\NeedsTeXFormat{LaTeX2e}
\ProvidesClass{krbook}[2026/12/27 《韩语DLC》版式]
% 三种输出：screen 屏幕彩色（默认）、print 印刷彩色（CMYK，双面）、mono 单色印刷
\def\kr@out{screen}
\DeclareOption{screen}{\def\kr@out{screen}}
\DeclareOption{print}{\def\kr@out{print}}
\DeclareOption{mono}{\def\kr@out{mono}}
\ProcessOptions\relax
\LoadClass[10pt,twoside]{article}
\RequirePackage[paperwidth=182mm,paperheight=257mm,inner=20mm,textwidth=108mm,top=22mm,textheight=212mm,headheight=12pt,headsep=6mm,footskip=9mm,nomarginpar]{geometry}
\RequirePackage[no-math]{luatexja-fontspec}
\RequirePackage{xcolor,array,luamplib}
\newdimen\fullw\fullw=145mm        % 通栏宽：正文栏 + 间隔 + 边栏
\newdimen\krmarginsep\krmarginsep=5mm
\newdimen\krmarginw\krmarginw=32mm
\directlua{krbook = require("krbook")}
\edef\kr@markattr{\directlua{tex.print(krbook.markattr)}}
\edef\kr@fullattr{\directlua{tex.print(krbook.fullattr)}}
\edef\kr@headattr{\directlua{tex.print(krbook.headattr)}}
\directlua{krbook.setup_colors("\kr@out")}
\def\kr@screen{screen}
% 屏幕版边栏固定在右侧；印刷版边栏总在外侧
\AtBeginDocument{\ifx\kr@out\kr@screen\evensidemargin\oddsidemargin\fi}

% ---------- 字体 ----------
% 每多一种字号就要多载入一批字体，全书只用 8、9.3、10、10.5、11.5、13、17、23 pt
\directlua{luaotfload.add_fallback("krserif",{"name:NotoSerifCJKkr-Regular:mode=node;script=hang;"})
  luaotfload.add_fallback("krsans",{"name:NotoSansCJKkr-Medium:mode=node;script=hang;"})}
\setmainfont{CharisSIL}[Extension=.ttf,UprightFont=*-Regular,BoldFont=*-Bold,ItalicFont=*-Italic,UprightFeatures={RawFeature={fallback=krserif}},BoldFeatures={RawFeature={fallback=krsans}}]
\setmainjfont{Noto Serif CJK SC}[JFM=quanjiao,BoldFont={Noto Sans CJK SC Medium},BoldFeatures={JFM=quanjiao}]
\setsansjfont{Noto Sans CJK SC}[JFM=quanjiao,BoldFont={Noto Sans CJK SC Bold},BoldFeatures={JFM=quanjiao}]
\setsansfont{Noto Sans CJK SC}[BoldFont={Noto Sans CJK SC Bold}]
\newjfontfamily\jafont{Noto Serif CJK JP}[JFM=ujis,BoldFont={Noto Sans CJK JP Medium},BoldFeatures={JFM=ujis}]
\newjfontfamily\hanjafont{Noto Serif CJK KR}[JFM=ujis]
\newfontfamily\kofont{Noto Serif CJK KR}[Script=Hangul,Language=Korean,WordSpace={1.25,1.6,.6},BoldFont={Noto Sans CJK KR Medium},BoldFeatures={Script=Hangul,Language=Korean}]
\newfontfamily\kosans{Noto Sans CJK KR}[Script=Hangul,Language=Korean,WordSpace={1.25,1.6,.6},BoldFont={Noto Sans CJK KR Bold},BoldFeatures={Script=Hangul,Language=Korean}]
\ltjsetparameter{jacharrange={-2,-7},xkanjiskip={.2\zw plus 1pt minus .5pt}}
% 韩文按西文断行；进入页眉、边栏前要用 \zhsetup 复位，否则会继承韩文设置而缺字
\newcommand\zhsetup{\normalfont\ltjsetparameter{jacharrange={-2,+3,+6,-7,+9}}}
\newcommand\kosetup{\kofont\ltjsetparameter{jacharrange={-3,-6,-7,-9}}}
\newcommand\ko[1]{{\kosetup #1}}
\newcommand\kohead[1]{{\kosetup\kosans\bfseries #1}}
\newcommand\ja[1]{{\jafont #1}}
\newcommand\ipa[1]{{\normalfont\ltjsetparameter{jacharrange={-2,-3,-9}}[#1]}}
\newcommand\ipaof[1]{\ipa{\directlua{tex.sprint(-2,krbook.ipa("\luaescapestring{#1}"))}}}

% ---------- 韩文标记 ----------
% \K{저<는> {대학교|大學校}<에서> [같이=가치] 가<<아서>>}
\protected\def\K#1{{\kosetup\directlua{krbook.K("\luaescapestring{\detokenize{#1}}")}}}
\newdimen\kr@raise\kr@raise=1.0em
\font\krrubylarge="name:NotoSansCJKkr-Regular:mode=node;script=hang;language=kor;" at 6.7pt
\font\krrubysmall="name:NotoSansCJKkr-Regular:mode=node;script=hang;language=kor;" at 6pt
\newcommand\krcell[2]{\leavevmode\begingroup
  \setbox0\hbox{#1}\setbox2\hbox{{\ifdim\f@size pt>11pt \krrubylarge\else\krrubysmall\fi\color{krhanja}#2}}%
  \hbox to\wd0{\rlap{\raise1.02em\hbox to\wd0{\hss\box2\hss}}\box0}\endgroup}
\newcommand\krgram[1]{\begingroup\directlua{if krbook.level >= 3 then tex.sprint("\\color{krgram}") krbook.newmark("gram") end}#1\endgroup}
\newcommand\krtarget[1]{\begingroup\directlua{if krbook.level >= 1 then tex.sprint("\\color{krgram}") krbook.newmark("target") end}#1\endgroup}
\newcommand\krsound[3]{\begingroup\directlua{if krbook.level >= 2 then krbook.newmark("sound") end}#1\endgroup
  \directlua{krbook.soundnote("\luaescapestring{\detokenize{#2}}","\luaescapestring{\detokenize{#3}}")}}
\newcommand\krpron[1]{{\color{krsound}\ko{\,[#1]}}}
\newcommand\krword[1]{\ko{#1}}
\newcommand\krhan[1]{{\color{krhanja}\ko{#1}}}
% 韩文正文。hanja: all/first/hard/none；size/lead 是字号和行距
\ExplSyntaxOn
\keys_define:nn{krbook/text}{
  size.tl_set:N=\l_kr_size_tl, lead.tl_set:N=\l_kr_lead_tl, hanja.tl_set:N=\l_kr_hanja_tl,
  save.tl_set:N=\l_kr_save_tl, save.initial:n={},
  size.initial:n=11.5, lead.initial:n=24, hanja.initial:n=all }
\NewDocumentEnvironment{krtext}{O{}+b}{
  \par\begingroup\keys_set:nn{krbook/text}{#1}
  \directlua{krbook.saved=krbook.hanja~krbook.hanja="\l_kr_hanja_tl"~
    krbook.texts["\l_kr_save_tl"]="\luaescapestring{\detokenize{#2}}"}
  \kosetup\fontsize{\l_kr_size_tl pt}{\l_kr_lead_tl pt}\selectfont
  \parindent1em\rightskip0pt plus5em\relax
  \directlua{krbook.K("\luaescapestring{\detokenize{#2}}")}\par
  \directlua{krbook.hanja=krbook.saved}\endgroup}{}
% 课末重读：把前面用 save=名字 存下的课文再排一遍，只留谚文
\NewDocumentCommand\kragain{O{}m}{
  \par\begingroup\keys_set:nn{krbook/text}{size=10.5,lead=19,#1}
  \kosetup\fontsize{\l_kr_size_tl pt}{\l_kr_lead_tl pt}\selectfont
  \parindent1em\rightskip0pt plus5em\relax
  \directlua{krbook.again("#2")}\par\endgroup}
\ExplSyntaxOff
% 对话：说话人的名字悬在左边，写在每段开头
\newcommand\say[1]{\hangindent3.2em\hangafter1\noindent\makebox[3.2em][l]{\fontsize{9.3pt}{12pt}\selectfont\kosans\bfseries\color{krslate}#1}\ignorespaces}
% 存下的课文有多少个词节
\newcommand\krcount[1]{\directlua{tex.sprint(krbook.words(krbook.texts["#1"]))}}
% 汉字、日语音读、韩语读音，三样不拆行
\newcommand\kry[3]{\mbox{\krhan{#1} \ja{#2} \ko{#3}}}
\newcommand\kryomi[3]{\kry{#1}{#2}{#3}\hskip1.1em plus.4em minus.2em\penalty0 }
\newcommand\krwords[1]{\directlua{tex.sprint(krbook.words("\luaescapestring{\detokenize{#1}}"))}}
% 音高线：\pitch{가구}{LH}，L 低、H 高，一个音节一个字母
\newcommand\pitch[2]{\leavevmode\begingroup\setbox0\hbox{\ko{#1}}\hbox{\directlua{krbook.pitch("#2",\number\wd0,\number\ht0)}\box0}\endgroup}
\newcommand\colorlevel[1]{\directlua{krbook.level=#1}}
\newcommand\hanjamode[1]{\directlua{krbook.hanja="#1"}}

% ---------- 边栏 ----------
\newbox\kr@notebox
\newcommand\side[1]{\begingroup
  \setbox\kr@notebox\vtop{\hsize\krmarginw\linewidth\hsize\columnwidth\hsize\zhsetup\fontsize{8pt}{12.5pt}\selectfont
    \attribute\kr@markattr-"7FFFFFFF\relax\attribute\kr@headattr-"7FFFFFFF\relax\attribute\kr@fullattr-"7FFFFFFF\relax
    \color@begingroup\normalcolor\parindent0pt\raggedright\hangindent1em\hangafter1\leavevmode #1\par\color@endgroup}%
  \directlua{if not krbook.dry then krbook.note(\number\kr@notebox) end}\endgroup}
% 生词：一行放得下就全写在一行，放不下就把“中文｜日语”另起一行
\newcommand\krglossline[3]{\setbox0\hbox{#1\hskip.5em #2\krbar\ja{#3}}%
  \ifdim\wd0>\hsize #1\hfil\break\hbox{#2}\krbar\ja{#3}\else\if\relax\detokenize{#3}\relax #1\hskip.5em #2\else\unhbox0 \fi\fi}
\newcommand\krbar{｜}
\newcommand\g[1]{\side{\directlua{krbook.gloss("\luaescapestring{#1}")}}}        % 生词，内容取自词库
\newcommand\gphrase[3]{\side{\krglossline{\ko{#1}}{#2}{#3}}}                       % 词组：韩文、中文、日语
\newcommand\gform[2]{\side{\setbox0\hbox{{\color{krgram}\ko{#1}}}\setbox2\hbox{\ja{#2}}% 语法形式，只给日语对应
  \copy0 \ifdim\dimexpr\wd0+\wd2+.5em>\hsize\hfil\break\else\hskip.5em\fi\unhbox2 }}
\newcommand\sidenote[2]{\side{\textbf{#1}\par\hangindent0pt\hangafter1\relax #2}}
\newcommand\sidewarn[2]{\side{\fboxsep1.4mm\hangindent0pt\hskip0pt\colorbox{krwarnbg}{\parbox[t]{\dimexpr\krmarginw-2.8mm}{\raggedright\textbf{#1}\par #2}}}}

% ---------- 通栏 ----------
% full 是不跨页的盒子；wide 是可跨页的通栏正文
\newenvironment{full}{\par\hbox attr\kr@fullattr=1 to\hsize\bgroup\begin{minipage}{\fullw}\parindent0pt}{\end{minipage}\hss\egroup}
\newenvironment{wide}{\par\attribute\kr@fullattr=1 \hsize\fullw\linewidth\fullw\columnwidth\fullw}{\par}

% ---------- 课首与标题 ----------
\newcommand\kr@head{}
\newcommand\kr@foot{}
\newcommand\lesson[5]{% 课号、标题、副标题、学完能做、要先会
  \directlua{krbook.chapter_end=true}\clearpage
  \directlua{krbook.chapter_end=false krbook.seen_hanja={} krbook.seen_sound={}}%
  \gdef\kr@head{第 #1 课\quad #2}\setcounter{krq}{0}%
  \pdfextension dest name{krl#1} xyz\relax
  \begin{full}\fboxsep0pt
    \colorbox{krslatebg}{\begin{minipage}{\fullw}\kern3.2mm\hskip4mm
      \begin{minipage}[c]{15mm}\colorbox{krslate}{\hbox to13mm{\hss\vrule width0pt height10.2mm depth2.8mm{\color{white}\sffamily\bfseries\fontsize{23pt}{23pt}\selectfont #1}\hss}}\end{minipage}%
      \begin{minipage}[c]{120mm}{\sffamily\bfseries\fontsize{17pt}{23pt}\selectfont #2}\hfill{\fontsize{10pt}{14pt}\selectfont #3}\\[1.2mm]
        \fontsize{9.3pt}{14pt}\selectfont\textbf{学完能做}\enspace #4\par\textbf{要先会}\enspace #5\end{minipage}\par\kern3.2mm\end{minipage}}%
  \end{full}\par\nobreak\vspace{3mm}}
\newcommand\kroutline[2]{\pdfextension outline goto name{krl#1} count 0{\directlua{tex.sprint(-2,krbook.utf16("\luaescapestring{#2}"))}}\relax}
% \sect[颜色]{标题}：hanja 汉字、gram 语法、sound 发音，其余用 slate
\newcommand\sect[2][slate]{\par\addvspace{4.2mm plus1.2mm minus.6mm}%
  {\attribute\kr@headattr=1 \noindent\sffamily\bfseries\fontsize{11.5pt}{16pt}\selectfont\color{kr#1}\rule[-.16em]{3.4pt}{1.08em}\hskip2mm #2\par}\nobreak\vspace{1mm}}
\newcommand\subsect[1]{\par\addvspace{2.6mm plus.6mm minus.4mm}{\attribute\kr@headattr=1 \noindent\sffamily\bfseries\fontsize{10pt}{15pt}\selectfont #1\par}\nobreak\vspace{.4mm}}
% 语法条目：形式、日语对应
\newcommand\grammar[2]{\par\addvspace{3mm plus1mm minus.6mm}%
  {\attribute\kr@headattr=1 \noindent\fboxsep1.4mm\colorbox{krgrambg}{\hbox to\dimexpr\hsize-2.8mm{{\color{krgram}\kosetup\kosans\bfseries\fontsize{13pt}{17pt}\selectfont #1}\hfil{\fontsize{10pt}{17pt}\selectfont\ja{#2}}}}\par}\nobreak\vspace{1.4mm}}
\newcommand\trap[1]{\par\addvspace{2mm}\noindent{\fboxsep2mm\colorbox{krwarnbg}{\parbox{\dimexpr\hsize-4mm}{\fontsize{9.3pt}{15.6pt}\selectfont\textbf{陷阱}\enspace #1}}}\par\addvspace{2mm}}

% ---------- 表格 ----------
% 列型用 L、C、R，单元格不会自动折行；放得进正文栏就用正文栏，放不下用通栏，再放不下就报错
% \begin{krtab}[color=gram,split]{LLL}{表头 & 表头 & 表头} 内容 \end{krtab}
% 词表的行：\vocab[列名][并排数]{课}{分组}
\NewDocumentCommand\vocab{O{谚文,汉字,发音,日语,中文,提示}O{1}mm}{\directlua{krbook.vocab("#3","#4","#1",#2)}}
\newcommand\kr@cf{}
\newcolumntype{L}{>{\kr@cf}l}\newcolumntype{C}{>{\kr@cf}c}\newcolumntype{R}{>{\kr@cf}r}
\newbox\kr@tab
\newdimen\kr@target
\newcount\kr@cols
\newcommand\krline[1]{\noalign{{\color{krslate}\hrule height #1}}}
\newcommand\krgroup[1]{\noalign{\gdef\kr@cf{}}\krline{.3pt}\multicolumn{\kr@cols}{@{\hskip1.6mm}l}{\attribute\kr@headattr=1 \sffamily\bfseries #1}\\}
\newcommand\cellstack[1]{\begin{tabular}[c]{@{}l@{}}#1\end{tabular}}
\ExplSyntaxOn
\tl_new:N\l_kr_tcolor_tl \tl_new:N\l_kr_tsize_tl \tl_new:N\l_kr_tlead_tl
\bool_new:N\l_kr_split_bool
\keys_define:nn{krbook/tab}{
  color.tl_set:N=\l_kr_tcolor_tl, size.tl_set:N=\l_kr_tsize_tl, lead.tl_set:N=\l_kr_tlead_tl,
  split.bool_set:N=\l_kr_split_bool, split.default:n=true,
  color.initial:n=slate, size.initial:n=9.3, lead.initial:n=15.6 }
\cs_new_protected:Npn\kr_build_table:nnn #1#2#3{
  \setbox\kr@tab\hbox{\fontsize{\l_kr_tsize_tl pt}{\l_kr_tlead_tl pt}\selectfont
    \gdef\kr@cf{\sffamily\bfseries}
    \begin{tabular}{@{\hskip1.6mm}#1@{\hskip1.6mm}}\krline{.8pt}#2\\\krline{.4pt}\noalign{\gdef\kr@cf{}}#3\krline{.8pt}\end{tabular}}
  \directlua{krbook.tablehead(\number\kr@tab,"\l_kr_tcolor_tl bg")}}
\NewDocumentEnvironment{krtab}{O{}mm+b}{
  \par\addvspace{2.6mm}\begingroup\keys_set:nn{krbook/tab}{#1}
  \tabcolsep1.5mm\kr@cols=\tl_count:n{#2}\relax
  \directlua{krbook.dry=true}\kr_build_table:nnn{#2}{#3}{#4}\directlua{krbook.dry=false}
  \ifdim\wd\kr@tab>\fullw
    \ClassError{krbook}{表格太宽：\the\wd\kr@tab，通栏只有 \the\fullw}{减列或缩短文字，不要让单元格折行。}
  \fi
  \ifdim\wd\kr@tab>\hsize\kr@target\fullw\else\kr@target\hsize\fi
  \ifnum\kr@cols>1 \advance\tabcolsep\dimexpr(\kr@target-\wd\kr@tab)/(2*\kr@cols-2)\relax\fi
  \kr_build_table:nnn{#2}{#3}{#4}
  \ifdim\kr@target>\hsize\def\kr@tattr{1}\else\def\kr@tattr{0}\fi
  \bool_if:NTF\l_kr_split_bool
    {\penalty\z@\directlua{krbook.splittable(\number\kr@tab,\kr@tattr)}}
    {\hbox attr\kr@fullattr=\kr@tattr~to\hsize{\box\kr@tab\hss}}
  \endgroup\par\addvspace{2.2mm}}{}
\ExplSyntaxOff

% ---------- 例句 ----------
% \ex{韩文}{日文}、\exok、\exno：日文放得下就并排，放不下就换到下一行
\newbox\kr@exa\newbox\kr@exb
\newdimen\kr@excol\kr@excol=67mm
\newcommand\kr@ex[4]{\par
  \setbox\kr@exa\hbox{\fontsize{10.5pt}{18pt}\selectfont\makebox[4.6mm][l]{#1}\K{#2}}%
  \setbox\kr@exb\hbox{\fontsize{9.3pt}{18pt}\selectfont\ja{#3}#4}%
  \ifdim\ht\kr@exa>13pt \vskip.9mm\relax\fi % 有注音的一行，和上一行拉开一点
  \ifdim\wd\kr@exa>\kr@excol\kr@exstack\else\ifdim\wd\kr@exb>\dimexpr\fullw-\kr@excol-2mm\kr@exstack\else
    \hbox attr\kr@fullattr=1 to\hsize{\vrule width0pt height11.6pt depth5pt\hbox to\dimexpr\kr@excol+2mm{\box\kr@exa\hfil}\box\kr@exb\hss}\fi\fi}
\newcommand\kr@exstack{\hbox to\hsize{\vrule width0pt height11.6pt depth4pt\box\kr@exa\hss}\nobreak
  \hbox to\hsize{\vrule width0pt height9pt depth5pt\hskip4.6mm\box\kr@exb\hss}}
\newcommand\ex[2]{\kr@ex{}{#1}{#2}{}}
\newcommand\exok[2]{\kr@ex{○}{#1}{#2}{}}
\newcommand\exno[2]{\kr@ex{×}{#1}{}{#2}\nobreak} % 错句后面跟着对的，两句不分在两页

% ---------- 习题 ----------
\newcounter{krq}
\newcommand\question[1]{\par\addvspace{1.8mm}\refstepcounter{krq}{\hangindent6mm\hangafter1\noindent\makebox[6mm][l]{\sffamily\bfseries\thekrq}#1\par}}
\newcommand\questionkeep[1]{\question{#1}\nobreak} % 后面跟表格时用，题目不和表格分家
% 四个选项按最宽的一个自动排成 4、2、1 列
\newcommand\choices[4]{\nobreak\begingroup\kosetup\fontsize{10.5pt}{17.5pt}\selectfont
  \setbox0\vbox{\halign{##\cr① #1\cr② #2\cr③ #3\cr④ #4\cr}}\dimen0\dimexpr\hsize-6mm\relax\dimen2\dimexpr\wd0+3mm\relax
  \def\kr@c##1##2{\hbox to\dimen4{##1 ##2\hss}}%
  \ifdim4\dimen2<\dimen0 \dimen4\dimexpr\dimen0/4\relax\hbox{\hskip6mm\kr@c①{#1}\kr@c②{#2}\kr@c③{#3}\kr@c④{#4}}%
  \else\ifdim2\dimen2<\dimen0 \dimen4\dimexpr\dimen0/2\relax\hbox{\hskip6mm\kr@c①{#1}\kr@c②{#2}}\nobreak\hbox{\hskip6mm\kr@c③{#3}\kr@c④{#4}}%
  \else\dimen4\dimen0\hbox{\hskip6mm\kr@c①{#1}}\nobreak\hbox{\hskip6mm\kr@c②{#2}}\nobreak\hbox{\hskip6mm\kr@c③{#3}}\nobreak\hbox{\hskip6mm\kr@c④{#4}}\fi\fi
  \endgroup}
% 一串词，空格隔开，可以在词之间换行
\newcommand\krlist[1]{\directlua{for w in ("\luaescapestring{\detokenize{#1}}"):gmatch("\csstring\%S+") do tex.sprint("\\mbox{\\ko{"..w.."}}\\hskip1.1em plus.4em minus.3em\\penalty0 ") end}\unskip}
% 描红格，放在课末，行数按剩余版面自动定
\newcommand\kr@cell[2]{\fboxsep0pt\fboxrule.35pt{\color{krslate!45}\fbox{\hbox to11.2mm{\hss\vrule width0pt height8.1mm depth3.1mm{\color{#1}\kosetup\kosans\fontsize{23pt}{23pt}\selectfont #2}\hss}}}\hskip-.35pt}
\newcommand\kr@row[1]{\hbox attr\kr@fullattr=1 to\hsize{#1\hss}\nointerlineskip\kern-.35pt}
\newcommand\writegrid[2]{\par\penalty\z@\directlua{krbook.grid("\luaescapestring{\detokenize{#2}}","#1")}\par}
\newcommand\blank[1][3em]{(\hspace{#1})}
% 汉文原文，字形用韩国的写法
\newenvironment{original}{\par\addvspace{1.6mm}\begingroup\leftskip1em\rightskip1em\parindent0pt\hanjafont\fontsize{11.5pt}{20pt}\selectfont}{\par\endgroup\addvspace{1.6mm}}
% 答案和出处用小字
\newenvironment{krsmall}{\par\begingroup\parindent0pt\fontsize{8pt}{13pt}\selectfont\raggedright}{\par\endgroup}
\newcommand\source[1]{\par\nobreak\vskip1.2mm\nobreak{\noindent\fontsize{8pt}{11.5pt}\selectfont\color{krslate}出处\enspace #1\par}}

% ---------- 页眉页脚 ----------
\newcommand\kr@legend{\directlua{if krbook.level >= 3 then tex.sprint("\\krlegendtext") end}}
\newcommand\krlegendtext{\krhan{\kosans 漢}\,汉字\quad\ko{\krgram{는}}\,助词和词尾\quad\ko{\krtarget{서}}\,本课新语法\quad{\begingroup\directlua{krbook.newmark("sound")}\ko{ㅇㅇ}\endgroup}\,读音和拼写不同}
\newcommand\kr@small{\zhsetup\normalcolor\fontsize{8pt}{10pt}\selectfont\sffamily}
\newcommand\kr@inner{\kr@head}
\newcommand\kr@outer{韩语DLC\quad 第一册}
\newcommand\volume[1]{\gdef\kr@outer{韩语DLC\quad #1}}
\def\ps@kr{%
  \def\@oddhead{\kr@small\hbox to\fullw{\kr@head\hfill\kr@outer}\hss}%
  \def\@oddfoot{\kr@small\hbox to\fullw{\kr@legend\hfill{\normalfont\fontsize{10pt}{10pt}\selectfont\thepage}}\hss}%
  \ifx\kr@out\kr@screen
    \let\@evenhead\@oddhead\let\@evenfoot\@oddfoot
  \else
    \def\@evenhead{\kr@small\hskip-\dimexpr\fullw-\textwidth\relax\hbox to\fullw{\kr@outer\hfill\kr@head}\hss}%
    \def\@evenfoot{\kr@small\hskip-\dimexpr\fullw-\textwidth\relax\hbox to\fullw{{\normalfont\fontsize{10pt}{10pt}\selectfont\thepage}\hfill\kr@legend}\hss}%
  \fi}
\pagestyle{kr}
\renewcommand\normalsize{\fontsize{10pt}{17pt}\selectfont}\normalsize
\parindent2em\raggedbottom\frenchspacing\clubpenalty10000\widowpenalty10000
\AtBeginDocument{\pdfextension info{/Title (\directlua{tex.sprint(-2,krbook.utf16("韩语DLC"))}) /Subject (CC BY-NC-SA 4.0)}}
\AtEndDocument{\directlua{krbook.chapter_end=true}}
\AddToHook{enddocument/afterlastpage}{\directlua{krbook.finish()}}
